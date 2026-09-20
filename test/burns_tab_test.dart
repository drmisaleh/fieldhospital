import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/body_region.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/burn_tbsa.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/fluid_calculators.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/fluid_order_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/unified_medication_form_dialog.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/burns_tab.dart';

AnatomicalInjury _burn(double coverage) => AnatomicalInjury.at(
      BodyRegions.byCode('anterior.chest.center')!,
      finding: 'Blast / Burn',
      area: InjuryArea(
        outline: const [
          InjuryPoint(0.3, 0.2),
          InjuryPoint(0.6, 0.2),
          InjuryPoint(0.6, 0.4),
        ],
        coverage: {'anterior.chest.center': coverage},
      ),
    );

Patient _patient(int age) => Patient(
      id: 'p1',
      name: 'Test',
      dateOfBirth: DateTime.now().subtract(Duration(days: 365 * age + 10)),
      nationalId: 'N1',
      gender: Gender.male,
      phoneNumbers: const [],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

ClinicalService _encounter({List<AnatomicalInjury>? injuries}) =>
    ClinicalService(
      id: 'e1',
      patientId: 'p1',
      type: ServiceType.er,
      timestamp: DateTime.now(),
      anatomicalInjuries: injuries,
    );

Future<void> _pump(WidgetTester tester, Patient patient,
    {List<AnatomicalInjury>? injuries}) async {
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: BurnsTab(
        patient: patient,
        encounter: _encounter(injuries: injuries),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  group('the shaded TBSA reaches a fluid order', () {
    // The panel accepted initialTbsaPercent for a while with nothing
    // supplying it, so a clinician read the figure off the map and retyped
    // it. These hold the seam shut at both ends.
    testWidgets('the panel seeds the burn field from it', (tester) async {
      tester.view.physicalSize = const Size(1400, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      FluidOrderDraft? draft;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FluidOrderPanel(
              mode: PrescribingMode.ivFluid,
              recordedWeightKg: 70,
              initialTbsaPercent: BurnTbsa.percentOf([_burn(1.0)]),
              onChanged: (d, _) => draft = d,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Burn Resuscitation'));
      await tester.pumpAndSettle();
      expect(draft!.tbsaPercent, closeTo(9.0, 0.0001));
    });

    test('a child contributes nothing, matching what the map withholds', () {
      // The guard lives where the value is computed, not only where it is
      // displayed, so an order cannot pick up an adult estimate for a child.
      const band = MciAgeBand.child;
      expect(BurnTbsa.appliesTo(band), isFalse);
    });
  });

  group('the burns module has a home outside MCI', () {
    test('it names a chart tab', () {
      final definition = ClinicalModule.burns.definition;
      expect(definition.tab, EncounterTab.burns);
    });

    test('the tab has a route slug of its own', () {
      expect(EncounterTab.fromSlug('burns'), EncounterTab.burns);
    });

    test('it is offered for any patient, not only MCI casualties', () {
      final definition = ClinicalModule.burns.definition;
      expect(definition.availableFor(_patient(30)), isTrue);
      expect(definition.availableFor(_patient(4)), isTrue);
    });
  });

  group('BurnsTab', () {
    testWidgets('shows the map and what has already been recorded',
        (tester) async {
      await _pump(tester, _patient(30), injuries: [_burn(1.0)]);
      expect(find.text('Burns & Injury Map'), findsOneWidget);
      expect(find.textContaining('Burn TBSA 9.0%'), findsOneWidget);
    });

    testWidgets('an adult is told the TBSA carries into a fluid order',
        (tester) async {
      await _pump(tester, _patient(30));
      expect(find.textContaining('carries into a fluid order'), findsOneWidget);
    });

    testWidgets('a child is told why no TBSA is estimated', (tester) async {
      await _pump(tester, _patient(5));
      expect(find.textContaining('not estimated for child'), findsOneWidget);
      expect(find.textContaining('adult proportions'), findsOneWidget);
    });

    testWidgets('nothing offers to save until something changes',
        (tester) async {
      await _pump(tester, _patient(30), injuries: [_burn(1.0)]);
      expect(find.byKey(const ValueKey('burns-save')), findsNothing);
    });
  });
}
