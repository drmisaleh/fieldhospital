// Regression tests for the Phase 2 continuous-infusion fixes:
// - catalog switch must clear the previous drug's rate guardrails
// - adjusting an infusion order must never compound the dosing unit onto
//   the numeric rate across repeated adjusts
// - titrating outside the prescribed min/max rate must be blocked pending
//   a mandatory, audit-logged override reason
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/unified_medication_form_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/infusion_action_dialog.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';

/// Reads the current text of the first TextFormField whose label matches
/// [label]. Matching on the controller's actual value (rather than on
/// visible Text widgets) avoids false positives/negatives from incidental
/// on-screen text.
String? _textOfFieldLabeled(WidgetTester tester, String label) {
  final finder = find.widgetWithText(TextFormField, label);
  if (finder.evaluate().isEmpty) return null;
  return tester.widget<TextFormField>(finder.first).controller?.text;
}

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

  group('Catalog switch clears stale infusion guardrails', () {
    testWidgets(
      'switching from Heparin to Maintenance Saline clears min/max rate guardrails rather than carrying them over',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1200, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: UnifiedMedicationFormDialog(
                patientId: 'p1',
                encounterId: 'e1',
                planId: 'plan1',
                onSubmit: (order, {changes, adjustmentReason}) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // The catalog chip row is a lazily-built horizontal ListView inside a
        // fixed-width (720px) dialog — items beyond the initial render range
        // don't exist in the tree until scrolled into it, so ensureVisible
        // (which requires the target element to already exist) isn't
        // sufficient; dragUntilVisible scrolls incrementally and re-checks.
        final catalogList = find.byType(ListView).first;

        await tester.dragUntilVisible(
          find.text('Heparin Infusion'),
          catalogList,
          const Offset(-100, 0),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Heparin Infusion'));
        await tester.pumpAndSettle();

        expect(
          _textOfFieldLabeled(tester, 'Min Rate Guardrail'),
          equals('500'),
        );
        expect(
          _textOfFieldLabeled(tester, 'Max Rate Guardrail'),
          equals('2000'),
        );

        await tester.dragUntilVisible(
          find.text('Maintenance 0.9% Saline'),
          catalogList,
          const Offset(-100, 0),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Maintenance 0.9% Saline'));
        await tester.pumpAndSettle();

        // Maintenance Saline has no min/max rate in the catalog — Heparin's
        // guardrails must not still be attached to this different drug.
        expect(_textOfFieldLabeled(tester, 'Min Rate Guardrail'), equals(''));
        expect(_textOfFieldLabeled(tester, 'Max Rate Guardrail'), equals(''));
      },
    );
  });

  group('Adjust round-trip does not compound the dosing unit onto the rate', () {
    // Each round is its own testWidgets (rather than two sequential
    // pumpWidget calls in one test) — swapping in a second full MaterialApp
    // tree via pumpWidget mid-test is unreliable with this Flutter version's
    // multi-view Navigator lifecycle and isn't what's under test here.
    Future<MedicationOrder> runAdjust(
      WidgetTester tester,
      MedicationOrder orig,
    ) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      MedicationOrder? result;
      await tester.pumpWidget(
        MaterialApp(
          // The ADJUST-mode "Active Regimen" diff banner renders
          // formattedRegimen in a non-wrapping Row with no Expanded — a
          // pre-existing, unrelated layout issue that overflows at normal
          // text scale regardless of how short the fixture's strings are.
          // Shrinking the text scale here only affects rendering size, not
          // any of the logic this test actually asserts on (the returned
          // MedicationOrder's string fields).
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(0.5)),
            child: child!,
          ),
          home: Scaffold(
            body: UnifiedMedicationFormDialog(
              patientId: 'p1',
              encounterId: 'e1',
              planId: 'plan1',
              mode: UnifiedMedicationFormMode.adjust,
              originalOrder: orig,
              onSubmit: (order, {changes, adjustmentReason}) {
                result = order;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Adjustment Reason *'),
        'Routine titration review',
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Confirm Regimen Adjustment'));
      await tester.tap(find.text('Confirm Regimen Adjustment'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      return result!;
    }

    // Kept short deliberately: the ADJUST-mode "Active Regimen" diff banner
    // renders formattedRegimen in a non-wrapping Row, and a long
    // name/regimen string overflows for reasons unrelated to what this test
    // checks.
    MedicationOrder buildNoradOrder({
      String infusionRate = '0.05 mcg/kg/min',
      String minInfusionRate = '0.02 mcg/kg/min',
      String maxInfusionRate = '0.5 mcg/kg/min',
      int version = 1,
    }) {
      final now = DateTime.now();
      return MedicationOrder(
        id: 'ord_norad_adjust',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'norad',
        medicationName: 'Norad',
        dose: '4',
        unit: 'mg',
        route: 'IV',
        schedule: MedicationSchedule(
          kind: ScheduleKind.continuous,
          infusionRate: infusionRate,
          dosingUnit: 'mcg/kg/min',
          minInfusionRate: minInfusionRate,
          maxInfusionRate: maxInfusionRate,
        ),
        startAt: now,
        createdAt: now,
        updatedAt: now,
        version: version,
      );
    }

    testWidgets(
      'a first adjust leaves infusionRate/min/maxInfusionRate as clean "value unit" strings',
      (WidgetTester tester) async {
        final adjusted = await runAdjust(tester, buildNoradOrder());
        expect(adjusted.infusionRate, equals('0.05 mcg/kg/min'));
        expect(adjusted.minInfusionRate, equals('0.02 mcg/kg/min'));
        expect(adjusted.maxInfusionRate, equals('0.5 mcg/kg/min'));
      },
    );

    testWidgets(
      'adjusting an order that was already adjusted once does not compound the dosing unit a second time',
      (WidgetTester tester) async {
        // Seeded directly with what a correct first-adjust result looks like
        // (a clean, single-unit combined string) — this is exactly the input
        // shape that used to trigger compounding on every subsequent adjust.
        final alreadyAdjustedOnce = buildNoradOrder(version: 2);
        final adjusted = await runAdjust(tester, alreadyAdjustedOnce);
        expect(adjusted.infusionRate, equals('0.05 mcg/kg/min'));
        expect(adjusted.minInfusionRate, equals('0.02 mcg/kg/min'));
        expect(adjusted.maxInfusionRate, equals('0.5 mcg/kg/min'));
      },
    );
  });

  group('InfusionActionDialog blocks out-of-range titration pending override', () {
    MedicationOrder buildGuardedOrder() {
      final now = DateTime.now();
      return MedicationOrder(
        id: 'ord_heparin_guard',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'heparin',
        medicationName: 'Heparin Infusion',
        dose: '25000',
        unit: 'units',
        route: 'IV',
        schedule: MedicationSchedule(
          kind: ScheduleKind.continuous,
          dosingUnit: 'units/hr',
          infusionRate: '1000 units/hr',
          minInfusionRate: '500 units/hr',
          maxInfusionRate: '2000 units/hr',
        ),
        startAt: now,
        createdAt: now,
        updatedAt: now,
        infusionState: const MedicationInfusionState(
          currentRate: '1000 units/hr',
        ),
      );
    }

    testWidgets(
      'entering a rate above the prescribed maximum blocks the action until an override reason is given',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1200, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        bool actionCompleted = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: InfusionActionDialog(
                order: buildGuardedOrder(),
                initialMode: InfusionActionMode.titrate,
                onActionCompleted:
                    ({
                      required mode,
                      required rate,
                      administeredBy,
                      administeredById,
                      witness,
                      witnessId,
                      witnessAttestationId,
                      lineSite,
                      pumpChannel,
                      rationale,
                      vitalTrigger,
                      bagVolumeMl,
                      fluidLot,
                      actionTime,
                      notes,
                    }) {
                      actionCompleted = true;
                    },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Prescribed max is 2000 units/hr — enter 3000, well outside range.
        await tester.enterText(
          find.widgetWithText(TextFormField, '1000'),
          '3000',
        );
        await tester.pumpAndSettle();
        // Why it is titrated is chosen, not written in.
        await tester.tap(find.byKey(const Key('infusion-titration-reason')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Anticoagulation / PTT target adjustment').last);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Confirm Rate Titration'));
        await tester.pumpAndSettle();

        // Must NOT apply immediately — must present the override prompt.
        expect(actionCompleted, isFalse);
        expect(find.text('Rate Outside Prescribed Limits'), findsOneWidget);

        // Declining the override must leave the action un-applied.
        await tester.tap(find.text('Cancel — Do Not Apply'));
        await tester.pumpAndSettle();
        expect(actionCompleted, isFalse);
      },
    );

    testWidgets(
      'providing an override reason applies the action and records the override in notes',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1200, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        bool actionCompleted = false;
        String? capturedRate;
        String? capturedNotes;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: InfusionActionDialog(
                order: buildGuardedOrder(),
                initialMode: InfusionActionMode.titrate,
                onActionCompleted:
                    ({
                      required mode,
                      required rate,
                      administeredBy,
                      administeredById,
                      witness,
                      witnessId,
                      witnessAttestationId,
                      lineSite,
                      pumpChannel,
                      rationale,
                      vitalTrigger,
                      bagVolumeMl,
                      fluidLot,
                      actionTime,
                      notes,
                    }) {
                      actionCompleted = true;
                      capturedRate = rate;
                      capturedNotes = notes;
                    },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, '1000'),
          '3000',
        );
        await tester.pumpAndSettle();
        // Why it is titrated is chosen, not written in.
        await tester.tap(find.byKey(const Key('infusion-titration-reason')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Anticoagulation / PTT target adjustment').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirm Rate Titration'));
        await tester.pumpAndSettle();

        expect(find.text('Rate Outside Prescribed Limits'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextField, 'Override Reason *'),
          'Physician verbally ordered higher rate for refractory hypercoagulability',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Override & Apply'));
        await tester.pumpAndSettle();

        expect(actionCompleted, isTrue);
        expect(capturedRate, equals('3000 units/hr'));
        expect(capturedNotes, contains('RATE GUARDRAIL OVERRIDDEN'));
        expect(
          capturedNotes,
          contains('Physician verbally ordered higher rate'),
        );
      },
    );
  });
}
