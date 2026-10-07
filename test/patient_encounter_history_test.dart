// The patient page lists encounters as compact rows that open the
// encounter. Each used to be a full card with its log, a vitals chart and
// up to nine workflow buttons, so a patient with a long history meant a
// long, slow page that did the encounter chart's job badly.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/profile/patient_encounter_history.dart';

final _now = DateTime(2026, 10, 7, 12);

ClinicalService _enc(
  String id,
  ServiceType type,
  DateTime at, {
  DateTime? discharged,
  DateTime? cancelled,
  bool booked = false,
}) =>
    ClinicalService(
      id: id,
      patientId: 'p1',
      type: type,
      timestamp: at,
      admissionDateTime: type == ServiceType.admission ? at : null,
      dischargeDateTime: discharged,
      cancelledAt: cancelled,
      cancelReason: cancelled == null ? null : 'Duplicate encounter',
      isAdmissionScheduled: booked,
    );

final _patient = Patient(
  id: 'p1',
  name: 'Amina Saleh',
  dateOfBirth: DateTime(1990),
  nationalId: 'NID-1',
  gender: Gender.female,
  phoneNumbers: const [],
  createdAt: _now,
  updatedAt: _now,
);

void main() {
  group('grouping by stay', () {
    test('visits during an admission sit under it; others stand alone, newest first', () {
      final adm = _enc('adm', ServiceType.admission, DateTime(2026, 9, 1),
          discharged: DateTime(2026, 9, 10));
      final during = _enc('er-during', ServiceType.er, DateTime(2026, 9, 5));
      final before = _enc('er-before', ServiceType.er, DateTime(2026, 8, 31));
      final after = _enc('opd-after', ServiceType.opd, DateTime(2026, 9, 20));

      final groups = PatientEncounterHistory.group([before, during, adm, after], now: _now);
      expect(groups.map((g) => g.encounter.id), ['opd-after', 'adm', 'er-before']);
      expect(groups[1].during.map((e) => e.id), ['er-during']);
    });

    test('an open admission gathers up to now; a booked or erroneous one gathers nothing', () {
      final open = _enc('open', ServiceType.admission, DateTime(2026, 10, 1));
      final visit = _enc('opd', ServiceType.opd, DateTime(2026, 10, 3));
      expect(
        PatientEncounterHistory.group([open, visit], now: _now).single.during.single.id,
        'opd',
      );

      final wrong = _enc('wrong', ServiceType.admission, DateTime(2026, 10, 1), cancelled: _now);
      final booked = _enc('booked', ServiceType.admission, DateTime(2026, 10, 1), booked: true);
      expect(PatientEncounterHistory.group([wrong, booked, visit], now: _now).length, 3);
    });

    test('the filters', () {
      final opd = _enc('opd', ServiceType.opd, _now);
      final er = _enc('er', ServiceType.er, _now, discharged: _now);
      expect(EncounterHistoryFilter.open.accepts(opd), isTrue);
      expect(EncounterHistoryFilter.open.accepts(er), isFalse);
      expect(EncounterHistoryFilter.er.accepts(er), isTrue);
      expect(EncounterHistoryFilter.admissions.accepts(er), isFalse);
    });
  });

  group('the list', () {
    tearDown(Get.reset);

    Future<void> pump(WidgetTester tester, List<ClinicalService> encs, {double scale = 1}) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(360, 1200),
            textScaler: TextScaler.linear(scale),
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              child: PatientEncounterHistory(
                patient: _patient,
                encounters: encs,
                parentEncounterId: 'er',
              ),
            ),
          ),
        ),
      ));
    }

    testWidgets('a row per encounter, marked where it stands', (tester) async {
      await pump(tester, [
        _enc('er', ServiceType.er, _now),
        _enc('adm', ServiceType.admission, DateTime(2026, 9, 1),
            discharged: DateTime(2026, 9, 3)),
        _enc('wrong', ServiceType.er, DateTime(2026, 8, 1), cancelled: DateTime(2026, 8, 1)),
      ]);
      expect(find.byKey(const ValueKey('encounter-row-er')), findsOneWidget);
      expect(find.text('Current visit'), findsOneWidget);
      expect(find.text('Discharged'), findsOneWidget);
      expect(find.text('Opened in error'), findsOneWidget);
      expect(find.text('Reason: Duplicate encounter'), findsOneWidget);
      // With no signed-in user nothing can be changed from the page.
      expect(find.byType(PopupMenuButton<String>), findsNothing);
    });

    testWidgets('a filter narrows the list, and a long history pages', (tester) async {
      final many = [
        for (var i = 0; i < 20; i++)
          _enc('opd$i', ServiceType.opd, DateTime(2026, 1, 1).add(Duration(days: i)),
              discharged: DateTime(2026, 1, 1).add(Duration(days: i, hours: 1))),
        _enc('er', ServiceType.er, _now),
      ];
      await pump(tester, many);
      expect(find.text('Show 6 more of 6'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('encounter-filter-er')));
      await tester.pump();
      expect(find.byKey(const ValueKey('encounter-row-er')), findsOneWidget);
      expect(find.byKey(const ValueKey('encounter-row-opd0')), findsNothing);
      expect(find.byKey(const Key('encounter-history-more')), findsNothing);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('fits a phone at ${(scale * 100).round()}% text', (tester) async {
        await pump(tester, [
          _enc('adm', ServiceType.admission, DateTime(2026, 10, 1)),
          _enc('er', ServiceType.er, DateTime(2026, 10, 2)),
          _enc('opd', ServiceType.opd, DateTime(2026, 10, 9), booked: true),
        ], scale: scale);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
