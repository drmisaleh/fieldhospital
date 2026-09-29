import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/fluid_calculators.dart';
import 'package:icrc_fieldhospital/data/models/stat_fluid_orders.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/fluid_order_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/unified_medication_form_dialog.dart';

// The ER and MCI fluid and blood shortcuts used to write free-text orders
// the blood bank and fluid chart never saw. They now open the fluid form on
// a draft, which these pin down.

MedicationOrder _order(FluidOrderDraft d) => d.toOrder(
      id: '',
      patientId: 'p',
      encounterId: 'e',
      planId: '',
      startAt: DateTime(2026, 9, 29, 10),
    );

List<String> _blocks(FluidOrderDraft d) => FluidSafety.check(d, now: DateTime.now())
    .where((w) => w.blocks)
    .map((w) => w.message)
    .toList();

void main() {
  group('the shortcuts are fluid and blood orders', () {
    test('two units of O-negative are a blood order, not a medication', () {
      final draft = StatFluid.emergencyONeg.draft();
      final order = _order(draft);

      expect(order.therapyCategory, TherapyCategory.bloodProduct);
      final blood = order.fluidProfile!.blood!;
      expect(blood.component, BloodComponent.prbc);
      expect(blood.units, 2);
      expect(blood.crossmatchStatus, CrossmatchStatus.emergencyUncrossmatchedONeg);
    });

    test('O-negative waits on consent and the reason for skipping crossmatch', () {
      final blocks = _blocks(StatFluid.emergencyONeg.draft());
      expect(blocks, contains(startsWith('Record that consent')));
      expect(blocks, contains(startsWith('Give the reason for emergency uncrossmatched blood')));
    });

    test('the massive transfusion protocol releases red cells, plasma and platelets', () {
      final draft = StatFluid.massiveTransfusion.draft();
      expect(draft.blood?.mtpPack, isNotNull);

      final pack = draft.massiveTransfusionPack(3);
      expect(pack.map((d) => d.blood!.component),
          [BloodComponent.prbc, BloodComponent.ffp, BloodComponent.platelets]);
      expect(pack.every((d) => d.blood!.units == 4 && d.blood!.mtpPack == 3), isTrue);
      expect(pack.map((d) => _order(d).therapyCategory).toSet(), {TherapyCategory.bloodProduct});
    });

    test('a litre bolus is an IV fluid the balance counts, ready to save', () {
      for (final (fluid, name) in [
        (StatFluid.ringersBolus, "Ringer's Lactate"),
        (StatFluid.salineBolus, '0.9% Sodium Chloride'),
      ]) {
        final draft = fluid.draft();
        final order = _order(draft);
        expect(order.therapyCategory, TherapyCategory.ivFluid, reason: name);
        expect(order.fluidProfile!.purpose, FluidPurpose.bolus, reason: name);
        expect(order.medicationName, startsWith(name));
        expect(order.dose, '1000');
        expect(_blocks(draft), isEmpty, reason: name);
      }
    });

    test('Parkland is a burn resuscitation on the weight the calculator used', () {
      final draft = parklandDraft(tbsaPercent: 30, weightKg: 70);
      expect(_blocks(draft), contains(startsWith('Enter the time of the burn')));

      final timed = FluidOrderDraft(
        purpose: draft.purpose,
        product: draft.product,
        tbsaPercent: draft.tbsaPercent,
        weightKg: draft.weightKg,
        weightEstimated: draft.weightEstimated,
        burnTime: DateTime.now().subtract(const Duration(hours: 1)),
      );
      final profile = _order(timed).fluidProfile!;
      expect(profile.purpose, FluidPurpose.burnResuscitation);
      expect(profile.tbsaPercent, 30);
      expect(profile.weightKgUsed, 70);
      expect(profile.weightEstimated, isTrue);
      expect(timed.product?.name, startsWith("Ringer's Lactate"));
    });
  });

  group('the fluid form opens on a draft', () {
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

    Future<FluidOrderDraft?> pumpPanel(
      WidgetTester tester, {
      required PrescribingMode mode,
      required FluidOrderDraft initial,
      bool allowMassiveTransfusion = false,
    }) async {
      FluidOrderDraft? emitted;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FluidOrderPanel(
              mode: mode,
              initial: initial,
              allowMassiveTransfusion: allowMassiveTransfusion,
              onChanged: (d, _) => emitted = d,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return emitted;
    }

    testWidgets('a burn order reopens with its extent and time', (tester) async {
      await bigScreen(tester);
      final burnTime = DateTime.now().subtract(const Duration(hours: 3));
      final emitted = await pumpPanel(
        tester,
        mode: PrescribingMode.ivFluid,
        initial: FluidOrderDraft(
          purpose: FluidPurpose.burnResuscitation,
          product: FluidFormulary.byName("Ringer's Lactate"),
          tbsaPercent: 30,
          burnTime: burnTime,
          burnFluidGivenMl: 500,
          weightKg: 70,
        ),
      );
      expect(emitted!.tbsaPercent, 30);
      expect(emitted.burnTime, burnTime);
      expect(emitted.burnFluidGivenMl, 500);
    });

    testWidgets('a new pack opens with the massive transfusion switch on', (tester) async {
      await bigScreen(tester);
      final emitted = await pumpPanel(
        tester,
        mode: PrescribingMode.bloodAndColloids,
        initial: StatFluid.massiveTransfusion.draft(),
        allowMassiveTransfusion: true,
      );
      final mtp = tester.widget<SwitchListTile>(find.byKey(const Key('fluid-mtp')));
      expect(mtp.value, isTrue);
      expect(emitted!.blood?.mtpPack, isNotNull);
      expect(find.text('Units of each'), findsOneWidget);
    });

    testWidgets('O-negative from the shortcut saves as a blood order once completed',
        (tester) async {
      await bigScreen(tester);
      final saved = <MedicationOrder>[];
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
                    planId: '',
                    mode: UnifiedMedicationFormMode.plan,
                    initialFluidDraft: StatFluid.emergencyONeg.draft(),
                    onSubmit: (order, {changes, adjustmentReason}) => saved.add(order),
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

      // Opened on blood, with the shortcut's units and crossmatch.
      expect(find.byType(FluidOrderPanel), findsOneWidget);
      expect(find.text('Reason for emergency release *'), findsOneWidget);

      // Nothing is saved until the prescriber says why and records consent.
      await tester.tap(find.text('Stage Medication Order'));
      await tester.pumpAndSettle();
      expect(saved, isEmpty);

      await tester.enterText(
        find.widgetWithText(TextField, 'Reason for emergency release *'),
        'Haemorrhagic shock, no time to crossmatch',
      );
      await tester.tap(find.byKey(const Key('fluid-consent')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stage Medication Order'));
      await tester.pumpAndSettle();

      expect(saved, hasLength(1));
      expect(saved.single.therapyCategory, TherapyCategory.bloodProduct);
      expect(saved.single.fluidProfile?.blood?.units, 2);
      expect(saved.single.fluidProfile?.blood?.emergencyReason,
          'Haemorrhagic shock, no time to crossmatch');
    });
  });
}
