import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/fluid_calculators.dart';
import 'package:icrc_fieldhospital/data/models/fluid_mar.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/medication_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/fluid_mar_section.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/fluid_order_panel.dart';

final _t0 = DateTime(2026, 9, 11, 8);

MedicationOrder _albumin(String name, {String id = 'a1'}) {
  return FluidOrderDraft(
    purpose: FluidPurpose.volumeExpansion,
    product: FluidFormulary.byName(name),
    volumeMl: 100,
    durationMinutes: 30,
  )
      .toOrder(id: id, patientId: 'p', encounterId: 'e', planId: 'plan', startAt: _t0)
      .copyWith(status: MedicationOrderStatus.active);
}

const _pack = BloodProductDetails(
  component: BloodComponent.prbc,
  units: 4,
  volumeMlPerUnit: 300,
  crossmatchStatus: CrossmatchStatus.emergencyUncrossmatchedONeg,
  emergencyReason: 'Haemorrhagic shock',
  maxDurationMinutes: 60,
  indication: 'Massive haemorrhage',
  consentRecorded: true,
  mtpPack: 1,
);

void main() {
  group('AlbuminDose', () {
    test('knows the strength, from the order or its name, and when vitals are needed', () {
      final strong = _albumin('Albumin 20%');
      final weak = _albumin('Albumin 5%');
      expect(AlbuminDose.isAlbumin(strong), isTrue);
      expect(strong.fluidProfile!.concentrationPercent, 20);
      expect(AlbuminDose.needsVitals(strong), isTrue);
      expect(AlbuminDose.needsVitals(weak), isFalse);

      final older = strong.copyWith(
        fluidProfile: const FluidProfile(
          purpose: FluidPurpose.volumeExpansion,
          fluidClass: FluidClass.albumin,
          productId: 'Albumin 25%',
        ),
      );
      expect(AlbuminDose.concentrationPercentOf(older), 25);
    });

    test('the strength survives the round trip through the database', () {
      final profile = FluidProfile.tryFromMap(_albumin('Albumin 20%').fluidProfile!.toMap())!;
      expect(profile.concentrationPercent, 20);
    });
  });

  group('Albumin through the controller and the mock', () {
    setUp(Get.reset);

    test('a start needs the batch; the batch and second nurse are recorded', () async {
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final medCtrl = Get.put<MedicationController>(MedicationController());
      medCtrl.bindEncounter(patientId: 'p', encounterId: 'e');
      final id = await medCtrl.prescribeMedication(_albumin('Albumin 20%', id: ''));
      final order = (await db.getMedicationOrdersForEncounterOnce('e')).firstWhere((o) => o.id == id);

      await expectLater(
        medCtrl.startBolus(order: order),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('batch'))),
      );

      await medCtrl.startBolus(order: order, lotNumber: ' ALB-2291 ', witnessId: 'n2');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final start = (await db.getMedicationAdministrationsForEncounterStream('e').first)
          .firstWhere((m) => m.eventType == BolusProgress.startEvent);
      expect(start.lotNumber, 'ALB-2291');
      expect(start.witnessId, 'n2');
      expect(start.notes, contains('Batch ALB-2291'));

      // The completion follows a start that has the batch.
      await medCtrl.completeBolus(order: order, volumeMl: 100, reassessment: 'Response: improved; MAP 70');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(
        (await db.getMedicationAdministrationsForEncounterStream('e').first)
            .where((m) => m.eventType == BolusProgress.completeEvent),
        hasLength(1),
      );
    });
  });

  group('Massive transfusion pack', () {
    test('releases packed red cells, plasma and platelets, the same units of each', () {
      final drafts = const FluidOrderDraft(purpose: FluidPurpose.transfusion, durationMinutes: 60, blood: _pack)
          .massiveTransfusionPack(2);
      expect(drafts.map((d) => d.blood!.component), FluidOrderDraft.massiveTransfusionComponents);
      for (final d in drafts) {
        final b = d.blood!;
        expect(b.units, 4);
        expect(b.mtpPack, 2);
        expect(b.crossmatchStatus, CrossmatchStatus.emergencyUncrossmatchedONeg);
        expect(b.emergencyReason, 'Haemorrhagic shock');
        expect(b.consentRecorded, isTrue);
        expect(b.volumeMlPerUnit, FluidFormulary.forComponent(b.component).volumesMl.first);
      }

      final order = drafts[1]
          .toOrder(id: 'x', patientId: 'p', encounterId: 'e', planId: 'plan', startAt: _t0, priority: ActionPriority.stat)
          .copyWith(status: MedicationOrderStatus.active);
      expect(order.therapyCategory, TherapyCategory.bloodProduct);
      expect(FluidProfile.tryFromMap(order.fluidProfile!.toMap())!.blood!.mtpPack, 2);
      expect(FluidPurposeBadge.describe(order)!.$1, 'MTP pack 2');
      expect(FluidPurposeBadge.describe(_albumin('Albumin 20%'))!.$1, 'Albumin 20%');
    });

    testWidgets('the blood panel offers the pack for a new order', (tester) async {
      tester.view.physicalSize = const Size(1400, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      FluidOrderDraft? draft;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FluidOrderPanel(
              mode: PrescribingMode.bloodAndColloids,
              initial: const FluidOrderDraft(
                purpose: FluidPurpose.transfusion,
                durationMinutes: 120,
                blood: BloodProductDetails(component: BloodComponent.prbc, units: 1, volumeMlPerUnit: 300),
              ),
              allowMassiveTransfusion: true,
              onChanged: (d, w) => draft = d,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Component'), findsWidgets);

      await tester.tap(find.byKey(const Key('fluid-mtp')));
      await tester.pumpAndSettle();
      expect(draft?.blood?.mtpPack, isNotNull);
      expect(draft?.blood?.units, 4);
      expect(find.textContaining('Pack of 4 units each'), findsOneWidget);
    });
  });

  group('Albumin dialogs', () {
    Future<List<T?>> open<T>(WidgetTester tester, Widget dialog) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final results = <T?>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async => results.add(await showDialog<T>(context: context, builder: (_) => dialog)),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return results;
    }

    testWidgets('starting albumin needs the batch; the second nurse is optional', (tester) async {
      final results = await open<AlbuminStart>(
        tester,
        AlbuminStartDialog(order: _albumin('Albumin 20%')),
      );
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(find.text('Enter the batch number from the bottle.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('albumin-lot')), 'ALB-2291');
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(results.single!.lotNumber, 'ALB-2291');
      expect(results.single!.witnessId, isNull);
    });

    testWidgets('completing concentrated albumin needs MAP and heart rate', (tester) async {
      final results = await open<BolusCompletion>(
        tester,
        BolusCompleteDialog(order: _albumin('Albumin 20%'), requireVitals: true),
      );
      // Measured, not written in from the order.
      await tester.enterText(find.byKey(const Key('bolus-volume')), '100');
      await tester.tap(find.text('Improved'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record'));
      await tester.pumpAndSettle();
      expect(find.text('Concentrated albumin: record MAP and heart rate.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('bolus-map')), '72');
      await tester.enterText(find.byKey(const Key('bolus-hr')), '96');
      await tester.tap(find.text('Record'));
      await tester.pumpAndSettle();
      expect(results.single!.reassessment, contains('MAP 72 mmHg'));
      expect(results.single!.reassessment, contains('HR 96/min'));
    });
  });
}
