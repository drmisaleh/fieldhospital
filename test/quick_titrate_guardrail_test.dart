import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/quick_titrate_medication_dialog.dart';

/// Guardrails are stored as "2000 units/hr". Parsing the whole string as a
/// number gave null, so the quick titrate dialog never enforced them.
void main() {
  final t0 = DateTime(2026, 9, 24, 8);

  final heparin = MedicationOrder(
    id: 'hep',
    patientId: 'p1',
    encounterId: 'e1',
    planId: 'plan1',
    medicationId: 'heparin',
    medicationName: 'Heparin',
    dose: '25000',
    unit: 'units',
    route: 'IV',
    schedule: const MedicationSchedule(
      kind: ScheduleKind.continuous,
      infusionRate: '1500 units/hr',
      dosingUnit: 'units/hr',
      minInfusionRate: '500 units/hr',
      maxInfusionRate: '2000 units/hr',
    ),
    course: const MedicationCourse(kind: CourseKind.untilDiscontinued),
    startAt: t0,
    createdAt: t0,
    updatedAt: t0,
    status: MedicationOrderStatus.active,
    infusionState: const MedicationInfusionState(
      status: 'running',
      currentRate: '1500 units/hr',
      runningSince: null,
      bagVolumeMl: 500,
      totalVolumeInfusedMl: 120,
    ),
  );

  testWidgets('a rate past the maximum asks for a reason and keeps the bag', (tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    MedicationOrder? staged;
    String? stagedReason;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: QuickTitrateMedicationDialog(
          order: heparin,
          onStage: (o, r) {
            staged = o;
            stagedReason = r;
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final rateField = find.byWidgetPredicate(
      (w) => w is TextField && w.controller?.text == '1500',
    );
    await tester.enterText(rateField, '3000');
    await tester.pumpAndSettle();
    expect(find.textContaining('exceeds the prescribed maximum'), findsOneWidget, reason: 'the banner fires on a parsed limit');

    await tester.enterText(find.byKey(const Key('titrate-reason')), 'APTT below range');
    await tester.tap(find.text('Stage Adjustment'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('titrate-guardrail-dialog')), findsOneWidget);
    expect(staged, isNull);

    await tester.enterText(find.byKey(const Key('titrate-guardrail-reason')), 'Consultant order, APTT subtherapeutic');
    await tester.tap(find.byKey(const Key('titrate-guardrail-confirm')));
    await tester.pumpAndSettle();

    expect(staged, isNotNull);
    expect(staged!.schedule.infusionRate, '3000 units/hr');
    expect(stagedReason, contains('RATE GUARDRAIL OVERRIDDEN'));
    expect(staged!.infusionState?.bagVolumeMl, 500, reason: 'the bag is carried, not dropped');
    expect(staged!.infusionState?.totalVolumeInfusedMl, 120);
  });
}
