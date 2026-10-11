import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fieldhospital/data/models/antenatal_visit.dart';
import 'package:fieldhospital/data/models/delivery_record.dart';
import 'package:fieldhospital/data/models/labour_record.dart';
import 'package:fieldhospital/data/models/patient.dart';
import 'package:fieldhospital/data/models/partograph.dart';
import 'package:fieldhospital/data/models/pregnancy.dart';
import 'package:fieldhospital/ui/features/patient/widgets/maternity/partograph_chart.dart';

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

  group('Delivery and newborns', () {
    Delivery delivery({int? loss, PlacentaDelivery? placenta, String? uterotonic = 'Oxytocin 10 IU IM',
            PerineumOutcome? perineum, bool? repaired}) =>
        Delivery(
          id: 'd1',
          pregnancyId: 'p1',
          encounterId: 'e1',
          patientId: 'm1',
          deliveredAt: _t0,
          mode: DeliveryMode.spontaneousVaginal,
          bloodLossMl: loss,
          placenta: placenta,
          uterotonic: uterotonic,
          perineum: perineum,
          perineumRepaired: repaired,
          createdAt: _t0,
        );
    Newborn baby({int order = 1, int? weight = 3200, int? apgar5 = 9, BirthOutcome outcome = BirthOutcome.live,
            String? patientId = 'np1'}) =>
        Newborn(
          id: 'n$order',
          deliveryId: 'd1',
          motherPatientId: 'm1',
          birthOrder: order,
          bornAt: _t0,
          sex: NewbornSex.female,
          outcome: outcome,
          weightG: weight,
          apgarMinuteFive: apgar5,
          patientId: patientId,
        );
    List<String> msgs(Delivery d, List<Newborn> b, {String? group}) =>
        DeliveryRules.findings(d, b, motherBloodGroup: group).map((f) => f.message).toList();

    test('round-trips with wire values and reads snake_case', () {
      final d = delivery(loss: 350, placenta: PlacentaDelivery.manualRemoval, perineum: PerineumOutcome.secondDegree)
          .copyWith(mode: DeliveryMode.caesarean, complications: ['Eclampsia'], motherCondition: MotherCondition.stable);
      final map = d.toMap();
      expect(map['mode'], 'caesarean');
      expect(map['placenta'], 'manual_removal');
      expect(map['perineum'], 'second_degree');
      final back = Delivery.fromMap({...map, 'blood_loss_ml': 350, 'created_at': '2026-09-15T08:00:00Z'});
      expect(back.mode, DeliveryMode.caesarean);
      expect(back.placenta, PlacentaDelivery.manualRemoval);
      expect(back.complications, ['Eclampsia']);

      final b = Newborn.fromMap({
        ...baby().toMap(),
        'apgar_minute_one': 7,
        'patient_id': 'np9',
      });
      expect(b.apgarMinuteOne, 7);
      expect(b.patientId, 'np9');
      expect(baby().toMap().containsKey('patientId'), isFalse, reason: 'only register_newborn links a patient');
    });

    test('outcomes and sex', () {
      expect(BirthOutcome.live.isLiveBorn, isTrue);
      expect(BirthOutcome.earlyNeonatalDeath.isLiveBorn, isTrue);
      expect(BirthOutcome.freshStillbirth.isLiveBorn, isFalse);
      expect(NewbornSex.indeterminate.gender, Gender.other);
      expect(NewbornSex.female.gender, Gender.female);
    });

    test('an uneventful delivery raises nothing', () {
      expect(msgs(delivery(loss: 250), [baby()]), isEmpty);
    });

    test('postpartum haemorrhage thresholds', () {
      expect(DeliveryRules.findings(delivery(loss: 600), [baby()]).single.severity, FindingSeverity.warning);
      expect(DeliveryRules.findings(delivery(loss: 1200), [baby()]).single.severity, FindingSeverity.critical);
    });

    test('third stage: retained placenta and missing uterotonic', () {
      final m = msgs(delivery(placenta: PlacentaDelivery.retained, uterotonic: null), [baby()]).join(' | ');
      expect(m, allOf(contains('Placenta retained'), contains('No uterotonic')));
    });

    test('an unrepaired third-degree tear', () {
      expect(msgs(delivery(perineum: PerineumOutcome.thirdDegree), [baby()]).single, contains('not yet repaired'));
      expect(msgs(delivery(perineum: PerineumOutcome.thirdDegree, repaired: true), [baby()]), isEmpty);
    });

    test('anti-D for an Rh-negative mother of a live baby only', () {
      // The mother's group on her patient record, not one typed on the
      // antenatal record.
      expect(msgs(delivery(), [baby()], group: 'O-').single, contains('anti-D'));
      expect(msgs(delivery(), [baby(outcome: BirthOutcome.maceratedStillbirth, patientId: null)], group: 'O-'), isEmpty);
      expect(msgs(delivery(), [baby()], group: 'O+'), isEmpty);
      expect(
        msgs(delivery(), [baby()]),
        isEmpty,
        reason: 'no group on record says nothing, rather than guessing',
      );
    });

    test('newborn weight, Apgar and registration, named per baby for twins', () {
      final m = msgs(delivery(), [
        baby(order: 1, weight: 1400, apgar5: 5),
        baby(order: 2, weight: 2300, apgar5: 3, patientId: null),
      ]).join(' | ');
      expect(m, allOf(contains('Baby 1 1400 g: very low'), contains('Baby 2 2300 g: low'),
          contains('Baby 1 Apgar 5'), contains('Baby 2 Apgar 3'), contains('Baby 2 not yet registered')));
    });
  });

  group('Antenatal visits', () {
    // LMP 1 Jan 2026: 28 weeks on 16 Jul 2026.
    final pregnancy = Pregnancy(id: 'p1', patientId: 'm1', lmp: DateTime(2026, 1, 1), createdAt: _t0);
    final at28 = DateTime(2026, 7, 16, 10);
    AntenatalVisit visit({
      DateTime? at,
      int? sys,
      int? dia,
      String? protein,
      double? hb,
      double? fundal,
      int? fhr,
      FetalPresentation? presentation,
      FetalMovements? movements,
      Oedema? oedema,
      TestResult? hiv,
      List<String> signs = const [],
      DateTime? next,
    }) =>
        AntenatalVisit(
          id: 'v1',
          pregnancyId: 'p1',
          encounterId: 'e1',
          patientId: 'm1',
          visitedAt: at ?? at28,
          systolic: sys,
          diastolic: dia,
          urineProtein: protein,
          haemoglobin: hb,
          fundalHeightCm: fundal,
          fetalHeartRate: fhr,
          presentation: presentation,
          fetalMovements: movements,
          oedema: oedema,
          hivResult: hiv,
          dangerSigns: signs,
          nextVisitOn: next,
        );
    List<String> msgs(AntenatalVisit v) => AntenatalRules.findings(v, pregnancy).map((f) => f.message).toList();

    test('round-trips with wire values and a date-only next visit', () {
      final v = visit(sys: 120, dia: 80, presentation: FetalPresentation.cephalic, hiv: TestResult.notDone,
          next: DateTime(2026, 8, 13));
      final map = v.toMap();
      expect(map['hivResult'], 'not_done');
      expect(map['nextVisitOn'], '2026-08-13');
      // A database row carries snake_case keys only.
      final row = {...map}..remove('fundalHeightCm')..remove('dangerSigns');
      final back = AntenatalVisit.fromMap({...row, 'fundal_height_cm': 28, 'danger_signs': ['Fever']});
      expect(back.hivResult, TestResult.notDone);
      expect(back.nextVisitOn, DateTime(2026, 8, 13));
      expect(back.fundalHeightCm, 28);
      expect(back.dangerSigns, ['Fever']);
    });

    test('a normal visit raises nothing', () {
      expect(msgs(visit(sys: 118, dia: 76, protein: 'neg', hb: 12, fundal: 28, fhr: 144,
          movements: FetalMovements.present, oedema: Oedema.none)), isEmpty);
    });

    test('blood pressure, with and without proteinuria', () {
      expect(msgs(visit(sys: 145, dia: 92)).single, contains('hypertension'));
      expect(AntenatalRules.findings(visit(sys: 165, dia: 100), pregnancy).single.severity, FindingSeverity.critical);
      expect(msgs(visit(sys: 145, dia: 92, protein: '++')).single, contains('pre-eclampsia'));
      expect(msgs(visit(sys: 162, dia: 112, protein: '+')).single, contains('severe features'));
      expect(msgs(visit(sys: 120, dia: 80, protein: 'trace')), isEmpty);
    });

    test('anaemia thresholds', () {
      expect(AntenatalRules.findings(visit(hb: 6.5), pregnancy).single.severity, FindingSeverity.critical);
      expect(AntenatalRules.findings(visit(hb: 9.8), pregnancy).single.severity, FindingSeverity.warning);
    });

    test('fundal height against gestation, 20 to 36 weeks only', () {
      expect(msgs(visit(fundal: 23)).single, contains('check growth'));
      expect(msgs(visit(fundal: 33)).single, contains('multiple pregnancy'));
      expect(msgs(visit(fundal: 30)), isEmpty);
      expect(msgs(visit(at: DateTime(2026, 3, 1), fundal: 25)), isEmpty, reason: 'under 20 weeks');
    });

    test('malpresentation matters from 36 weeks', () {
      expect(msgs(visit(presentation: FetalPresentation.breech)), isEmpty);
      expect(msgs(visit(at: DateTime(2026, 9, 12), presentation: FetalPresentation.breech)).single,
          contains('Breech presentation'));
    });

    test('fetal movements, danger signs and positive tests', () {
      final f = AntenatalRules.findings(
          visit(movements: FetalMovements.absent, signs: ['Vaginal bleeding'], hiv: TestResult.positive), pregnancy);
      expect(f.first.severity, FindingSeverity.critical);
      expect(f.map((x) => x.message).join(' | '),
          allOf(contains('Danger signs: Vaginal bleeding'), contains('No fetal movements'), contains('HIV positive')));
    });

    test('an overdue next visit, from the latest visit only', () {
      final older = visit(at: DateTime(2026, 6, 1), next: DateTime(2026, 6, 29));
      final latest = visit(at: DateTime(2026, 7, 1), next: DateTime(2026, 7, 29));
      expect(AntenatalRules.scheduleFindings([older, latest], DateTime(2026, 7, 20)), isEmpty);
      expect(AntenatalRules.scheduleFindings([older, latest], DateTime(2026, 8, 1)).single.message,
          contains('overdue by 3 days'));
      expect(AntenatalRules.scheduleFindings(const [], DateTime(2026, 8, 1)), isEmpty);
    });
  });

  group('MaternityStatus', () {
    final now = DateTime(2026, 9, 15, 12);
    Pregnancy preg(String id, {PregnancyStatus status = PregnancyStatus.active, DateTime? endedAt}) => Pregnancy(
          id: id,
          patientId: 'm1',
          status: status,
          lmp: DateTime(2026, 1, 1),
          createdAt: _t0,
          endedAt: endedAt,
        );
    LabourRecord labour(String pregnancyId, {LabourStatus status = LabourStatus.active}) => LabourRecord(
          id: 'l-$pregnancyId',
          pregnancyId: pregnancyId,
          encounterId: 'e1',
          patientId: 'm1',
          status: status,
          createdAt: _t0,
        );

    test('pregnant with her gestation', () {
      final s = MaternityStatus.of('m1', [preg('p1')], const [], now);
      expect(s?.kind, MaternityStatusKind.pregnant);
      expect(s?.label, 'Pregnant · 36w 5d');
    });

    test('an open labour outranks the pregnancy; a closed one does not', () {
      expect(MaternityStatus.of('m1', [preg('p1')], [labour('p1')], now)?.label, 'In labour · 36w 5d');
      expect(MaternityStatus.of('m1', [preg('p1')], [labour('p1', status: LabourStatus.ended)], now)?.kind,
          MaternityStatusKind.pregnant);
    });

    test('postnatal day counts from the delivery, for 42 days', () {
      final delivered = preg('p1', status: PregnancyStatus.delivered, endedAt: DateTime(2026, 9, 12, 23));
      expect(MaternityStatus.of('m1', [delivered], const [], now)?.label, 'Postnatal day 3');
      final long = preg('p1', status: PregnancyStatus.delivered, endedAt: DateTime(2026, 7, 1));
      expect(MaternityStatus.of('m1', [long], const [], now), isNull);
    });

    test('a new pregnancy outranks an earlier delivery; others see nothing', () {
      final delivered = preg('p0', status: PregnancyStatus.delivered, endedAt: DateTime(2026, 9, 1));
      expect(MaternityStatus.of('m1', [delivered, preg('p1')], const [], now)?.kind, MaternityStatusKind.pregnant);
      expect(MaternityStatus.of('someone-else', [preg('p1')], const [], now), isNull);
      expect(MaternityStatus.of('m1', [preg('p1', status: PregnancyStatus.ended, endedAt: now)], const [], now),
          isNull);
    });
  });
}
