// Care gaps: a child's vaccinations against the EPI schedule, a pregnancy's
// antenatal care against WHO's eight contacts, from what the chart holds.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/antenatal_visit.dart';
import 'package:icrc_fieldhospital/data/models/care_gaps.dart';
import 'package:icrc_fieldhospital/data/models/immunisation.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/pregnancy.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/care_gaps_card.dart';

final _today = DateTime(2026, 10, 6);

Immunisation _dose(String vaccine, int dose) => Immunisation(
      id: '$vaccine$dose',
      patientId: 'p1',
      vaccine: vaccine,
      dose: dose,
      givenOn: _today,
    );

Pregnancy _pregnancy({required int weeksToday}) => Pregnancy(
      id: 'preg1',
      patientId: 'p1',
      lmp: _today.subtract(Duration(days: weeksToday * 7)),
      createdAt: _today,
    );

AntenatalVisit _anc(DateTime at, {
  TestResult? hiv,
  TestResult? syphilis,
  double? hb,
  int? td,
  int? ipt,
  DateTime? next,
}) =>
    AntenatalVisit(
      id: 'anc${at.millisecondsSinceEpoch}',
      pregnancyId: 'preg1',
      encounterId: 'e1',
      patientId: 'p1',
      visitedAt: at,
      hivResult: hiv,
      syphilisResult: syphilis,
      haemoglobin: hb,
      ttDose: td,
      iptDose: ipt,
      nextVisitOn: next,
    );

void main() {
  group('a child\'s vaccinations', () {
    test('an eleven-week-old with only the birth doses is due the six- and ten-week ones', () {
      final dob = _today.subtract(const Duration(days: 75));
      final gaps = childImmunisationGaps(
        dob,
        [_dose('BCG', 1), _dose('OPV', 0), _dose('HepB', 0)],
        _today,
      );
      expect(gaps.map((g) => g.title), [
        'Penta 1', 'OPV 1', 'PCV 1', 'Rota 1',
        'Penta 2', 'OPV 2', 'PCV 2', 'Rota 2',
      ]);
      // Six-week doses more than four weeks late are overdue; ten-week ones just due.
      expect(gaps.first.level, CareGapLevel.overdue);
      expect(gaps.last.level, CareGapLevel.due);
      expect(gaps.first.dose?.vaccine, 'Penta');
    });

    test('BCG and rotavirus are not offered past their catch-up age; nothing after five', () {
      final twoAndAHalf = _today.subtract(const Duration(days: 900));
      final titles = childImmunisationGaps(twoAndAHalf, const [], _today).map((g) => g.title);
      expect(titles, isNot(contains('BCG')));
      expect(titles, isNot(contains('Rota 1')));
      expect(titles, contains('Measles-rubella 2'));
      expect(childImmunisationGaps(_today.subtract(const Duration(days: 6 * 365)), const [], _today), isEmpty);
    });
  });

  group('antenatal care', () {
    test('a first contact, and every test, when none is recorded', () {
      final gaps = antenatalGaps(_pregnancy(weeksToday: 18), const [], _today);
      expect(gaps.map((g) => g.id), ['anc-contact', 'anc-hiv', 'anc-syphilis', 'anc-hb', 'anc-td', 'anc-iptp']);
      expect(gaps.first.level, CareGapLevel.overdue, reason: 'past 16 weeks without a contact');
    });

    test('a booked contact missed is overdue; tests done are not asked again', () {
      final gaps = antenatalGaps(
        _pregnancy(weeksToday: 24),
        [
          _anc(_today.subtract(const Duration(days: 30)),
              hiv: TestResult.negative,
              syphilis: TestResult.negative,
              hb: 11.2,
              td: 1,
              ipt: 1,
              next: _today.subtract(const Duration(days: 7))),
        ],
        _today,
      );
      expect(gaps.map((g) => g.id), ['anc-contact', 'anc-iptp']);
      expect(gaps.first.level, CareGapLevel.overdue);
    });

    test('the next WHO contact falls due by gestation when none was booked', () {
      final gaps = antenatalGaps(
        _pregnancy(weeksToday: 20),
        [
          _anc(_today.subtract(const Duration(days: 49)),
              hiv: TestResult.negative, syphilis: TestResult.negative, hb: 12, td: 1, ipt: 1),
        ],
        _today,
      );
      expect(gaps.first.title, 'Antenatal contact (20 weeks)');
      expect(gaps.first.level, CareGapLevel.due);
      // A test marked not done is not a test.
      final notDone = antenatalGaps(
        _pregnancy(weeksToday: 10),
        [_anc(_today, hiv: TestResult.notDone)],
        _today,
      );
      expect(notDone.map((g) => g.id), contains('anc-hiv'));
    });

    test('an ended pregnancy has none', () {
      final ended = Pregnancy(
        id: 'preg1',
        patientId: 'p1',
        status: PregnancyStatus.delivered,
        lmp: _today.subtract(const Duration(days: 280)),
        createdAt: _today,
      );
      expect(antenatalGaps(ended, const [], _today), isEmpty);
    });
  });

  group('on the visit', () {
    late MockDatabaseService db;

    setUp(() {
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
    });
    tearDown(Get.reset);

    Patient patient(DateTime dob, Gender gender) => Patient(
          id: 'p1',
          name: 'Child',
          nationalId: 'N1',
          dateOfBirth: dob,
          gender: gender,
          phoneNumbers: const [],
          createdAt: _today,
          updatedAt: _today,
        );

    Future<void> pump(WidgetTester tester, Patient p, {double scale = 1}) async {
      await tester.binding.setSurfaceSize(const Size(360, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(body: SingleChildScrollView(child: CareGapsCard(patient: p, encounterId: 'e1'))),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('a child\'s doses due, in full at 200% text', (tester) async {
      await pump(tester, patient(DateTime.now().subtract(const Duration(days: 50)), Gender.female), scale: 2);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('care-gaps-card')), findsOneWidget);
      expect(find.text('Penta 1'), findsOneWidget);
    });

    testWidgets('an adult who is not pregnant has no card', (tester) async {
      await pump(tester, patient(DateTime(1990), Gender.male));
      expect(find.byKey(const Key('care-gaps-card')), findsNothing);
    });

    test('a dose is recorded once', () async {
      await db.addImmunisation(_dose('Penta', 1));
      await expectLater(db.addImmunisation(_dose('Penta', 1)), throwsA(isA<StateError>()));
      expect((await db.getImmunisationsForPatientStream('p1').first).single.vaccine, 'Penta');
    });
  });
}
