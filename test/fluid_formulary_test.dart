import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/fluid_calculators.dart';
import 'package:icrc_fieldhospital/data/models/master_data_audit_event.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/fluid_formulary_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/fluid_order_panel.dart';

void main() {
  setUp(Get.reset);

  group('FluidProduct', () {
    test('survives a round trip through its map, history included', () {
      final product = FluidProduct(
        'Sterofundin ISO',
        FluidClass.crystalloidIsotonic,
        const [500, 1000],
        id: 'fp_x',
        sodiumMmolPerL: 145,
        potassiumMmolPerL: 4,
        chlorideMmolPerL: 127,
        osmolarity: 309,
        sortOrder: 35,
        createdAt: DateTime(2026, 9, 11),
        history: [
          MasterDataAuditEvent(
            eventId: 'e1',
            timestamp: DateTime(2026, 9, 11),
            userId: 'u1',
            userName: 'Pharmacist',
            action: 'create',
          ),
        ],
      );
      final restored = FluidProduct.fromMap(product.toMap(), docId: 'fp_x');
      expect(restored.name, 'Sterofundin ISO');
      expect(restored.volumesMl, [500, 1000]);
      expect(restored.sodiumMmolPerL, 145);
      expect(restored.osmolarity, 309);
      expect(restored.sortOrder, 35);
      expect(restored.therapy, TherapyCategory.ivFluid);
      expect(restored.history.single.action, 'create');
    });

    test('blood components are blood products', () {
      final prbc = FluidFormulary.forComponent(BloodComponent.prbc);
      expect(prbc.therapy, TherapyCategory.bloodProduct);
      final restored = FluidProduct.fromMap(prbc.toMap());
      expect(restored.component, BloodComponent.prbc);
    });

    test('changesFrom lists what an edit changed', () {
      const before = FluidProduct('Saline', FluidClass.crystalloidIsotonic, [500]);
      const after = FluidProduct('0.9% Saline', FluidClass.crystalloidIsotonic, [500, 1000]);
      final changes = after.changesFrom(before);
      expect(changes.keys, containsAll(['name', 'volumesMl']));
      expect(changes['name'], {'from': 'Saline', 'to': '0.9% Saline'});
    });
  });

  group('FluidFormulary', () {
    test('offers the table\'s active fluids, or the built-in list until it loads', () {
      expect(FluidFormulary.offered(const []), FluidFormulary.builtIn);
      const custom = FluidProduct('Sterofundin ISO', FluidClass.crystalloidIsotonic, [500]);
      const archived = FluidProduct('Old Saline', FluidClass.crystalloidIsotonic, [500], isActive: false);
      expect(FluidFormulary.offered(const [custom, archived]), [custom]);
    });

    test('an archived fluid is not offered but still resolves by name', () {
      const archived = FluidProduct('Old Saline', FluidClass.crystalloidIsotonic, [500], isActive: false);
      const live = FluidProduct('New Saline', FluidClass.crystalloidIsotonic, [500]);
      expect(FluidFormulary.forPurpose(FluidPurpose.maintenance, const [archived, live]), [live]);
      expect(FluidFormulary.byName('Old Saline', const [archived, live]), archived);
    });
  });

  group('MockDatabaseService formulary', () {
    test('is seeded with the built-in list, in its order', () async {
      final db = MockDatabaseService();
      final products = await db.getFluidProductsStream().first;
      expect(products.length, FluidFormulary.builtIn.length);
      expect(products.first.name, '0.9% Sodium Chloride');
      expect(products.every((p) => p.id.isNotEmpty && p.isActive), isTrue);
    });

    test('adds and updates a fluid, and refuses a second fluid of the same name', () async {
      final db = MockDatabaseService();
      final id = await db.addFluidProduct(
          const FluidProduct('Sterofundin ISO', FluidClass.crystalloidIsotonic, [500]));
      var products = await db.getFluidProductsStream().first;
      expect(products.any((p) => p.id == id && p.name == 'Sterofundin ISO'), isTrue);

      final added = products.firstWhere((p) => p.id == id);
      await db.updateFluidProduct(added.copyWith(isActive: false));
      products = await db.getFluidProductsStream().first;
      expect(products.firstWhere((p) => p.id == id).isActive, isFalse);

      await expectLater(
        db.addFluidProduct(const FluidProduct('0.9% sodium chloride', FluidClass.crystalloidIsotonic, [500])),
        throwsStateError,
      );
    });
  });

  group('FluidProductDialog', () {
    Future<List<FluidProductEdit?>> pumpDialog(
      WidgetTester tester, {
      FluidProduct? existing,
      Set<String> taken = const {},
    }) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final results = <FluidProductEdit?>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                results.add(await showDialog<FluidProductEdit>(
                  context: context,
                  builder: (_) => FluidProductDialog(existing: existing, takenNames: taken),
                ));
              },
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return results;
    }

    testWidgets('adds a crystalloid with its bag sizes', (tester) async {
      final results = await pumpDialog(tester);
      await tester.enterText(find.byKey(const Key('fp-name')), 'Sterofundin ISO');
      await tester.enterText(find.byKey(const Key('fp-volumes')), '500, 1000');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.byType(FluidProductDialog), findsNothing);
      final product = results.single!.product;
      expect(product.name, 'Sterofundin ISO');
      expect(product.volumesMl, [500, 1000]);
      expect(product.therapy, TherapyCategory.ivFluid);
      expect(results.single!.reason, isNull);
    });

    testWidgets('refuses a name already in the formulary', (tester) async {
      await pumpDialog(tester, taken: {'0.9% sodium chloride'});
      await tester.enterText(find.byKey(const Key('fp-name')), '0.9% Sodium Chloride');
      await tester.enterText(find.byKey(const Key('fp-volumes')), '500');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.textContaining('already in the formulary'), findsOneWidget);
      expect(find.byType(FluidProductDialog), findsOneWidget);
    });

    testWidgets('an edit needs a reason, and keeps the fluid\'s id and history', (tester) async {
      final existing = FluidFormulary.builtIn.first.copyWith(id: 'fp_1');
      final results = await pumpDialog(tester, existing: existing);
      await tester.enterText(find.byKey(const Key('fp-volumes')), '250, 500, 1000, 2000');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Give a reason for the change.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('fp-reason')), 'Pharmacy now stocks 2 L bags');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.byType(FluidProductDialog), findsNothing);
      final edit = results.single!;
      expect(edit.product.id, 'fp_1');
      expect(edit.product.volumesMl, [250, 500, 1000, 2000]);
      expect(edit.reason, 'Pharmacy now stocks 2 L bags');
      expect(edit.product.changesFrom(existing).keys, ['volumesMl']);
    });
  });

  testWidgets('the fluid panel offers the fluids it is given', (tester) async {
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    FluidOrderDraft? draft;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: FluidOrderPanel(
            mode: PrescribingMode.ivFluid,
            products: const [
              FluidProduct('Sterofundin ISO', FluidClass.crystalloidIsotonic, [500, 1000]),
            ],
            onChanged: (d, w) => draft = d,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(draft?.product?.name, 'Sterofundin ISO');
    expect(find.text('Sterofundin ISO'), findsOneWidget);
  });
}
