// A clinic sets its own wait limits and childhood vaccination schedule;
// one that sets none keeps the standard limits and the WHO EPI baseline.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/care_gaps.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/immunisation.dart';
import 'package:icrc_fieldhospital/data/models/outpatient_clinic.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/clinic_vaccine_schedule_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_visit_actions.dart';

final _at = DateTime(2026, 10, 6, 8);

OutpatientClinic _clinic({
  int? waitLong,
  int? waitTooLong,
  int? readyLong,
  int? readyTooLong,
  List<EpiDose>? schedule,
}) =>
    OutpatientClinic(
      id: 'c1',
      name: 'Dressing clinic',
      code: 'DRS',
      availableDays: const [],
      startTime: '08:00',
      endTime: '13:00',
      createdAt: _at,
      waitLongMinutes: waitLong,
      waitTooLongMinutes: waitTooLong,
      readyLongMinutes: readyLong,
      readyTooLongMinutes: readyTooLong,
      vaccineSchedule: schedule,
    );

void main() {
  group('wait limits', () {
    test('a clinic that sets none keeps the standard; one that sets some keeps the rest', () {
      expect(_clinic().waitLimits.waitLong, const Duration(minutes: 30));
      final own = _clinic(waitLong: 15, waitTooLong: 25).waitLimits;
      expect(own.waitLong, const Duration(minutes: 15));
      expect(own.waitTooLong, const Duration(minutes: 25));
      expect(own.readyLong, const Duration(minutes: 10));
    });

    test('the board colours a wait by its clinic\'s limits', () {
      final visit = ClinicalService(id: 'v', patientId: 'p', type: ServiceType.opd, timestamp: _at);
      final twenty = _at.add(const Duration(minutes: 20));
      expect(opdWaitLevel(visit, now: twenty), OpdWaitLevel.ok);
      expect(
        opdWaitLevel(visit, now: twenty, limits: _clinic(waitLong: 15, waitTooLong: 25).waitLimits),
        OpdWaitLevel.long,
      );
      expect(
        opdWaitLevel(visit, now: _at.add(const Duration(minutes: 26)),
            limits: _clinic(waitLong: 15, waitTooLong: 25).waitLimits),
        OpdWaitLevel.tooLong,
      );
    });

    test('are kept, and cleared together', () {
      final c = _clinic(waitLong: 15, waitTooLong: 25, readyLong: 5, readyTooLong: 8);
      final back = OutpatientClinic.fromMap(c.toMap());
      expect([back.waitLongMinutes, back.waitTooLongMinutes, back.readyLongMinutes, back.readyTooLongMinutes],
          [15, 25, 5, 8]);
      final cleared = c.copyWith(clearWaitLimits: true);
      expect(cleared.waitLongMinutes, isNull);
      expect(cleared.waitLimits.waitLong, const Duration(minutes: 30));
      final reset = c.copyWith(clearWaitLimits: true, waitLongMinutes: 40);
      expect(reset.waitLongMinutes, 40);
      expect(reset.readyTooLongMinutes, isNull);
    });
  });

  group('vaccine schedule', () {
    const yellowFever = EpiDose('YF', 1, 'Yellow fever', 274, '9 months');

    test('a clinic that keeps none checks the WHO EPI baseline', () {
      expect(_clinic().schedule, same(epiSchedule));
      expect(OutpatientClinic.fromMap(_clinic().toMap()).vaccineSchedule, isNull);
    });

    test('its own is kept in age order, and an unreadable entry is left out', () {
      final c = OutpatientClinic.fromMap({
        ..._clinic().toMap(),
        'vaccineSchedule': [
          yellowFever.toMap(),
          {'vaccine': 'BCG', 'dose': 1, 'label': 'BCG', 'dueAtDays': 0, 'dueAtLabel': 'birth'},
          {'vaccine': '', 'dueAtDays': 3},
          'nonsense',
        ],
      });
      expect(c.schedule.map((d) => d.label), ['BCG', 'Yellow fever']);
    });

    test('a child is checked against the clinic\'s schedule', () {
      final dob = _at.subtract(const Duration(days: 300));
      final gaps = childImmunisationGaps(dob, const [], _at, schedule: const [yellowFever]);
      expect(gaps.map((g) => g.title), ['Yellow fever']);
      expect(gaps.single.dose?.vaccine, 'YF');
    });

    testWidgets('a dose is added in its age order, and the schedule becomes the clinic\'s own',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: ClinicVaccineScheduleDialog(clinic: _clinic())),
      ));
      expect(find.text('WHO EPI baseline'), findsOneWidget);
      expect(find.byKey(const Key('vaccine-schedule-baseline')), findsNothing);

      await tester.tap(find.byKey(const Key('vaccine-schedule-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('vaccine-dose-vaccine')), 'YF');
      await tester.enterText(find.byKey(const Key('vaccine-dose-label')), 'Yellow fever');
      await tester.enterText(find.byKey(const Key('vaccine-dose-age')), '9');
      await tester.tap(find.byKey(const Key('vaccine-dose-done')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('vaccine-dose-YF-1')), findsOneWidget);
      expect(find.text('at 9 months'), findsWidgets);
      expect(find.text('This clinic\'s own schedule'), findsOneWidget);
      expect(find.byKey(const Key('vaccine-schedule-baseline')), findsOneWidget);
    });
  });
}
