// The MAR at shift change: what is overdue, due, missed, held, given and
// still to be reassessed, and what comes next - over midnight too
// (MedicationHandover).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/medication_handover.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/services/medication_scheduler_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/medication_handover_dialog.dart';

void main() {
  final day = DateTime(2026, 10, 8);

  MedicationOrder order(String id, DateTime start, {int every = 4, ScheduleKind kind = ScheduleKind.fixedInterval}) =>
      MedicationOrder(
        id: id,
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: id,
        medicationName: id,
        dose: '1',
        unit: 'g',
        route: 'IV',
        schedule: MedicationSchedule(kind: kind, intervalHours: kind == ScheduleKind.prn ? null : every),
        startAt: start,
        createdAt: start,
        updatedAt: start,
      );

  MedicationAdministrationRecord record(
    String orderId,
    DateTime at, {
    AdministrationStatus status = AdministrationStatus.given,
    String? reasonNotGiven,
    String? prnReason,
    DateTime? reassessDueAt,
  }) =>
      MedicationAdministrationRecord(
        id: '$orderId-${at.hour}${at.minute}',
        medicationOrderId: orderId,
        medicationName: orderId,
        patientId: 'p1',
        encounterId: 'e1',
        scheduledTime: at,
        administeredTime: at,
        doseGiven: '1',
        administeredDoseUnit: 'g',
        routeUsed: 'IV',
        status: status,
        reasonNotGiven: reasonNotGiven,
        prnReason: prnReason,
        reassessDueAt: reassessDueAt,
        createdAt: at,
      );

  MedicationHandover handoverAt(DateTime now, List<MedicationOrder> orders, List<MedicationAdministrationRecord> records) {
    final projection = MedicationSchedulerService.projectChart(orders: orders, marRecords: records, referenceTime: now);
    return MedicationHandover.of(projection: projection, orders: orders, administrations: records, now: now);
  }

  test('the shift began at 06:00, 12:00 or 18:00, the night one the evening before', () {
    expect(MedicationHandover.shiftStartOf(DateTime(2026, 10, 8, 10)), DateTime(2026, 10, 8, 6));
    expect(MedicationHandover.shiftStartOf(DateTime(2026, 10, 8, 12)), DateTime(2026, 10, 8, 12));
    expect(MedicationHandover.shiftStartOf(DateTime(2026, 10, 8, 23)), DateTime(2026, 10, 8, 18));
    expect(MedicationHandover.shiftStartOf(DateTime(2026, 10, 8, 2)), DateTime(2026, 10, 7, 18));
  });

  group('at 10:00', () {
    final now = day.add(const Duration(hours: 10));
    final cef = order('Ceftriaxone', day.add(const Duration(hours: 2))); // 02, 06, 10, 14
    final pip = order('Piperacillin', day.add(const Duration(hours: 8, minutes: 30)), every: 6); // 08:30, 14:30
    final dex = order('Dexamethasone', day.add(const Duration(hours: 7)), every: 24);
    final morphine = order('Morphine', day, kind: ScheduleKind.prn);
    final records = [
      record('Ceftriaxone', day.add(const Duration(hours: 6, minutes: 5))),
      record('Dexamethasone', day.add(const Duration(hours: 7, minutes: 10)),
          status: AdministrationStatus.held, reasonNotGiven: 'Nil by mouth for theatre'),
      record('Morphine', day.add(const Duration(hours: 9)),
          prnReason: 'Pain 7/10', reassessDueAt: day.add(const Duration(hours: 9, minutes: 30))),
    ];
    final h = handoverAt(now, [cef, pip, dex, morphine], records);

    test('sorts what is outstanding', () {
      expect(h.missed.map((s) => (s.order.id, s.scheduledTime.hour)), [('Ceftriaxone', 2)]);
      expect(h.overdue.map((s) => s.order.id), ['Piperacillin']);
      expect(h.dueNow.map((s) => (s.order.id, s.scheduledTime.hour)), [('Ceftriaxone', 10)]);
    });

    test('says what happened this shift', () {
      expect(h.notGiven.single.reasonNotGiven, 'Nil by mouth for theatre');
      expect(h.given.map((r) => r.medicationOrderId), ['Morphine', 'Ceftriaxone']);
      expect(h.reassessments.single.medicationOrderId, 'Morphine');
    });

    test('and what is due next', () {
      expect(h.dueNext.map((d) => (d.order.id, d.at.hour)), [('Ceftriaxone', 14), ('Piperacillin', 14)]);
    });

    test('reads as text', () {
      final text = h.toPlainText();
      expect(text, startsWith('Medication handover - Morning shift, from 06:00 to 10:00'));
      expect(text, contains('Missed (1)\n- Ceftriaxone 1 g IV due 02:00'));
      expect(text, contains('Dexamethasone 1 g IV held at 07:10: Nil by mouth for theatre'));
      expect(text, contains('Morphine 1 g IV given 09:00 for Pain 7/10, reassessment due since 09:30'));
    });
  });

  test("the next six hours go over midnight, which the chart's list does not", () {
    final now = day.add(const Duration(hours: 22, minutes: 15));
    final cef = order('Ceftriaxone', day.add(const Duration(hours: 2)));
    final h = handoverAt(now, [cef], [record('Ceftriaxone', day.add(const Duration(hours: 22)))]);
    expect(h.dueNext.map((d) => d.at), [day.add(const Duration(hours: 26))]);
    expect(h.toPlainText(), contains('at 9 Oct 02:00'));
  });

  test('a quiet chart says so', () {
    final h = handoverAt(day.add(const Duration(hours: 10)), const [], const []);
    expect(h.isEmpty, isTrue);
    expect(h.toPlainText(), endsWith('Nothing outstanding.'));
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('the dialog holds at ${(scale * 100).round()}% text', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final now = day.add(const Duration(hours: 10));
      final h = handoverAt(now, [order('Ceftriaxone', day.add(const Duration(hours: 2)))], const []);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: MediaQueryData(size: const Size(800, 1400), textScaler: TextScaler.linear(scale)),
          child: Scaffold(body: MedicationHandoverDialog(handover: h)),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('mar-handover-missed')), findsOneWidget);
      expect(find.byKey(const ValueKey('mar-handover-due')), findsOneWidget);
      expect(find.byKey(const ValueKey('mar-handover-given')), findsNothing);
    });
  }
}
