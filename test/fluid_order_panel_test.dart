import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/fluid_calculators.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/fluid_order_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/unified_medication_form_dialog.dart';

void main() {
  setUp(Get.reset);

  Future<void> bigScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('a bolus by weight shows its volume and pump rate, and reports the draft',
      (tester) async {
    await bigScreen(tester);
    FluidOrderDraft? draft;
    List<FluidWarning> warnings = const [];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: FluidOrderPanel(
            mode: PrescribingMode.ivFluid,
            recordedWeightKg: 70,
            weightRecordedAt: DateTime.now().subtract(const Duration(hours: 2)),
            onChanged: (d, w) {
              draft = d;
              warnings = w;
            },
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Resuscitation / Bolus'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dose by weight (mL/kg)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('fluid-ml-per-kg')), '30');
    await tester.pumpAndSettle();

    expect(draft?.purpose, FluidPurpose.bolus);
    expect(draft?.effectiveVolumeMl, 2100);
    expect(draft?.effectiveRateMlPerHr, 4200);
    expect(warnings.where((w) => w.blocks), isEmpty);
    expect(find.textContaining('pump rate 4200 mL/hr'), findsOneWidget);
  });

  testWidgets('a transfusion is blocked until consent is recorded', (tester) async {
    await bigScreen(tester);
    List<FluidWarning> warnings = const [];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: FluidOrderPanel(
            mode: PrescribingMode.bloodAndColloids,
            onChanged: (d, w) => warnings = w,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('fluid-indication')), 'Hb 6.0 g/dL');
    await tester.pumpAndSettle();
    expect(warnings.where((w) => w.blocks).map((w) => w.message),
        contains(startsWith('Record that consent')));

    await tester.tap(find.byKey(const Key('fluid-consent')));
    await tester.pumpAndSettle();
    expect(warnings.where((w) => w.blocks), isEmpty);
  });

  testWidgets('the prescribing form switches to IV fluid and saves a tagged fluid order',
      (tester) async {
    await bigScreen(tester);
    MedicationOrder? saved;
    await tester.pumpWidget(GetMaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => showDialog(
                context: context,
                builder: (_) => UnifiedMedicationFormDialog(
                  patientId: 'p',
                  encounterId: 'e',
                  planId: 'plan',
                  onSubmit: (order, {changes, adjustmentReason}) => saved = order,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('IV Fluid Therapy'));
    await tester.pumpAndSettle();
    expect(find.text('Maintenance'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('fluid-rate')), '100');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activate Medication Order'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.therapyCategory, TherapyCategory.ivFluid);
    expect(saved!.fluidProfile?.purpose, FluidPurpose.maintenance);
    expect(saved!.schedule.kind, ScheduleKind.continuous);
    expect(saved!.infusionRate, '100 mL/hr');
    expect(saved!.medicationName, '0.9% Sodium Chloride');
  });
}
