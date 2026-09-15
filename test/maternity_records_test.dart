import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/labour_record.dart';
import 'package:icrc_fieldhospital/data/models/partograph.dart';
import 'package:icrc_fieldhospital/data/models/pregnancy.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/maternity/partograph_chart.dart';

final _t0 = DateTime(2026, 9, 15, 8);

PartographObservation _obs(
  double hours, {
  double? cervix,
  int? fhr,
  Liquor? liquor,
  int? systolic,
  int? diastolic,
  int? pulse,
  double? temp,
}) =>
    PartographObservation(
      id: 'o$hours',
      labourId: 'l1',
      observedAt: _t0.add(Duration(minutes: (hours * 60).round())),
      cervixCm: cervix,
      fetalHeartRate: fhr,
      liquor: liquor,
      systolic: systolic,
      diastolic: diastolic,
      maternalPulse: pulse,
      temperature: temp,
    );

List<String> _messages(List<PartographFinding> f) => f.map((x) => x.message).toList();

void main() {
  group('Pregnancy dates', () {
    final p = Pregnancy(id: 'p', patientId: 'x', lmp: DateTime(2026, 1, 1), createdAt: _t0);

    test('EDD is the LMP plus 280 days', () {
      expect(p.effectiveEdd, DateTime.utc(2026, 10, 8));
      expect(p.effectiveEddSource, EddSource.lmp);
    });

    test('gestation counts from the EDD', () {
      expect(p.gestationDaysOn(DateTime(2026, 1, 1)), 0);
      expect(p.gestationDaysOn(DateTime(2026, 9, 15)), 257);
      expect(p.gestationLabelOn(DateTime(2026, 9, 15)), '36w 5d');
    });

    test('an ultrasound EDD wins over the LMP', () {
      final us = p.copyWith(edd: DateTime(2026, 10, 1), eddSource: EddSource.ultrasound);
      expect(us.effectiveEdd, DateTime.utc(2026, 10, 1));
      expect(us.effectiveEddSource, EddSource.ultrasound);
      expect(us.gestationLabelOn(DateTime(2026, 10, 1)), '40w 0d');
    });

    test('no dates means no gestation', () {
      final none = Pregnancy(id: 'p', patientId: 'x', createdAt: _t0);
      expect(none.effectiveEdd, isNull);
      expect(none.gestationLabelOn(_t0), isNull);
    });

    test('obstetric summary', () {
      final g = p.copyWith(gravida: 3, para: 1, abortions: 1, livingChildren: 1);
      expect(g.obstetricSummary, 'G3 P1+1 (1 living)');
      expect(p.obstetricSummary, 'G? P?+0');
    });

    test('round-trips dates as date-only and reads snake_case', () {
      final full = p.copyWith(edd: DateTime(2026, 10, 1), eddSource: EddSource.ultrasound, rhesus: Rhesus.negative,
          riskFactors: ['Anaemia']);
      final map = full.toMap();
      expect(map['lmp'], '2026-01-01');
      expect(map['edd'], '2026-10-01');
      final back = Pregnancy.fromMap({
        ...map,
        'living_children': 2,
        'created_at': '2026-09-15T08:00:00Z',
      });
      expect(back.lmp, DateTime(2026, 1, 1));
      expect(back.eddSource, EddSource.ultrasound);
      expect(back.rhesus, Rhesus.negative);
      expect(back.riskFactors, ['Anaemia']);
      expect(back.livingChildren, 2);
    });
  });

  group('Partograph lines', () {
    test('the alert line starts at the first observation at 4 cm or more', () {
      final start = Partograph.alertStart([_obs(0, cervix: 3), _obs(4, cervix: 5), _obs(6, cervix: 7)]);
      expect(start?.at, _t0.add(const Duration(hours: 4)));
      expect(start?.cervixCm, 5);
    });

    test('latent phase only: no alert line', () {
      expect(Partograph.alertStart([_obs(0, cervix: 2), _obs(4, cervix: 3)]), isNull);
    });

    test('alert rises 1 cm/h to 10; action runs 4 h behind', () {
      final start = AlertLineStart(_t0, 4);
      expect(Partograph.alertLineAt(start, _t0.add(const Duration(hours: 3))), 7);
      expect(Partograph.alertLineAt(start, _t0.add(const Duration(hours: 9))), 10);
      expect(Partograph.actionLineAt(start, _t0.add(const Duration(hours: 3))), isNull);
      expect(Partograph.actionLineAt(start, _t0.add(const Duration(hours: 6))), 6);
      expect(Partograph.alertTimeFor(start, 8), _t0.add(const Duration(hours: 4)));
      expect(Partograph.actionTimeFor(start, 8), _t0.add(const Duration(hours: 8)));
    });
  });

  group('Partograph findings', () {
    final now = _t0.add(const Duration(hours: 4, minutes: 10));

    test('on the alert line is normal progress', () {
      final f = Partograph.findings([_obs(0, cervix: 4, fhr: 140), _obs(4, cervix: 8, fhr: 138)], now);
      expect(_messages(f).where((m) => m.contains('line')), isEmpty);
    });

    test('right of the alert line warns', () {
      final f = Partograph.findings([_obs(0, cervix: 4, fhr: 140), _obs(4, cervix: 6, fhr: 140)], now);
      expect(f.first.severity, FindingSeverity.warning);
      expect(_messages(f).first, contains('alert line'));
    });

    test('at the action line is critical', () {
      final later = _t0.add(const Duration(hours: 6, minutes: 5));
      final f = Partograph.findings([_obs(0, cervix: 4, fhr: 140), _obs(6, cervix: 6, fhr: 140)], later);
      expect(f.first.severity, FindingSeverity.critical);
      expect(f.first.message, contains('action line'));
    });

    test('fetal heart thresholds', () {
      expect(Partograph.findings([_obs(0, fhr: 170)], _t0).single.severity, FindingSeverity.warning);
      expect(Partograph.findings([_obs(0, fhr: 95)], _t0).single.severity, FindingSeverity.critical);
      expect(Partograph.findings([_obs(0, fhr: 140)], _t0), isEmpty);
    });

    test('the latest reading counts, not an older one', () {
      expect(Partograph.findings([_obs(0, fhr: 95), _obs(0.5, fhr: 140)], _t0.add(const Duration(minutes: 30))),
          isEmpty);
    });

    test('maternal blood pressure, pulse, temperature and liquor', () {
      final f = Partograph.findings(
          [_obs(0, systolic: 165, diastolic: 100, pulse: 110, temp: 38.4, liquor: Liquor.meconium)], _t0);
      expect(f.first.severity, FindingSeverity.critical);
      expect(_messages(f).join(' | '), allOf(contains('severe hypertension'), contains('Maternal pulse 110'),
          contains('38.4'), contains('Meconium')));
    });

    test('exams fall due in the active phase', () {
      final f = Partograph.findings([_obs(0, cervix: 5, fhr: 140)], _t0.add(const Duration(hours: 5)));
      final m = _messages(f).join(' | ');
      expect(m, contains('Vaginal examination due'));
      expect(m, contains('Fetal heart rate due'));
    });

    test('nothing falls due in the latent phase or at full dilatation', () {
      final later = _t0.add(const Duration(hours: 5));
      expect(_messages(Partograph.findings([_obs(0, cervix: 3, fhr: 140)], later)), isEmpty);
      expect(_messages(Partograph.findings([_obs(0, cervix: 10, fhr: 140)], later)), isEmpty);
    });
  });

  group('PartographChart', () {
    final labour = [
      _obs(0, cervix: 4, fhr: 140, liquor: Liquor.clear, systolic: 120, diastolic: 80),
      _obs(0.5, fhr: 150),
      _obs(2, cervix: 5, fhr: 170, liquor: Liquor.meconium),
      _obs(4, cervix: 6, fhr: 138),
    ].map((o) => PartographObservation.fromMap({
          ...o.toMap(),
          'descentFifths': o.cervixCm == null ? null : 10 - o.cervixCm!.round() - 1,
          'moulding': 1,
          'contractionCount': 3,
          'contractionSeconds': 35,
        }, docId: o.id)).toList();

    for (final brightness in Brightness.values) {
      testWidgets('draws a labour in ${brightness.name} mode without errors', (tester) async {
        await tester.pumpWidget(MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Scaffold(
            body: SingleChildScrollView(
              child: PartographChart(observations: labour, startedAt: _t0),
            ),
          ),
        ));
        expect(find.byType(PartographChart), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('draws an empty labour', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: PartographChart(observations: const [], startedAt: _t0)),
      ));
      expect(tester.takeException(), isNull);
    });
  });
}
