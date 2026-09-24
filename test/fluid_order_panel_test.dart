import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/fluid_calculators.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/fluid_order_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/unified_medication_form_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';

void main() {
  // The prescribing form reads the chart's medications through PatientScope,
  // so the registry has to exist the way it does in the app.
  setUp(() {
    Get.reset();
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    Get.put<PatientRepository>(PatientRepository(db));
    Get.put(PatientSessionRegistry());
  });

  tearDown(Get.reset);


  Future<void> bigScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets(
    'a burn order seeds its TBSA from the injury map and computes a rate',
    (tester) async {
      await bigScreen(tester);
      FluidOrderDraft? draft;
      List<FluidWarning> warnings = const [];
      final burnTime = DateTime.now().subtract(const Duration(hours: 2));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FluidOrderPanel(
                mode: PrescribingMode.ivFluid,
                recordedWeightKg: 70,
                weightRecordedAt: DateTime.now().subtract(
                  const Duration(hours: 1),
                ),
                initialTbsaPercent: 30,
                onChanged: (d, w) {
                  draft = d;
                  warnings = w;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Burn Resuscitation'));
      await tester.pumpAndSettle();

      // The extent carries over from what was shaded on the body map.
      expect(find.byKey(const Key('fluid-tbsa')), findsOneWidget);
      expect(draft!.tbsaPercent, 30);

      // Until the burn's time is known the order is blocked, because the rate
      // depends on how long ago it happened.
      expect(draft!.burnTime, isNull);
      expect(
        warnings.any((w) => w.blocks && w.message.contains('time of the burn')),
        isTrue,
      );

      // Supply it the way the picker would, and the formula runs.
      final withTime = FluidOrderDraft(
        purpose: draft!.purpose,
        product: draft!.product,
        weightKg: draft!.weightKg,
        tbsaPercent: draft!.tbsaPercent,
        burnTime: burnTime,
      );
      final burn = withTime.burnResuscitationAt(DateTime.now());
      expect(burn!.totalFirst24hMl, closeTo(8400, 1));
      expect(burn.currentRateMlPerHr, closeTo(4200 / 6, 1));
      expect(
        FluidSafety.check(withTime, now: DateTime.now()).where((w) => w.blocks),
        isEmpty,
      );
    },
  );

  testWidgets(
    'a bolus by weight shows its volume and pump rate, and reports the draft',
    (tester) async {
      await bigScreen(tester);
      FluidOrderDraft? draft;
      List<FluidWarning> warnings = const [];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FluidOrderPanel(
                mode: PrescribingMode.ivFluid,
                recordedWeightKg: 70,
                weightRecordedAt: DateTime.now().subtract(
                  const Duration(hours: 2),
                ),
                onChanged: (d, w) {
                  draft = d;
                  warnings = w;
                },
              ),
            ),
          ),
        ),
      );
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
    },
  );

  testWidgets('a transfusion is blocked until consent is recorded', (
    tester,
  ) async {
    await bigScreen(tester);
    List<FluidWarning> warnings = const [];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FluidOrderPanel(
              mode: PrescribingMode.bloodAndColloids,
              onChanged: (d, w) => warnings = w,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('fluid-indication')),
      'Hb 6.0 g/dL',
    );
    await tester.pumpAndSettle();
    expect(
      warnings.where((w) => w.blocks).map((w) => w.message),
      contains(startsWith('Record that consent')),
    );

    await tester.tap(find.byKey(const Key('fluid-consent')));
    await tester.pumpAndSettle();
    expect(warnings.where((w) => w.blocks), isEmpty);
  });

  testWidgets(
    'the prescribing form switches to IV fluid and saves a tagged fluid order',
    (tester) async {
      await bigScreen(tester);
      MedicationOrder? saved;
      await tester.pumpWidget(
        GetMaterialApp(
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
                      onSubmit: (order, {changes, adjustmentReason}) =>
                          saved = order,
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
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
    },
  );
}
