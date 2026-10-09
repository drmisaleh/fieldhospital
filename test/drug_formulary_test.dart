import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/drug.dart';
import 'package:icrc_fieldhospital/data/models/drug_product.dart';
import 'package:icrc_fieldhospital/data/models/master_data_audit_event.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/drug_formulary_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/unified_medication_form_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';

const ceftriaxone = DrugProduct(
  id: 'dp_cef', genericName: 'Ceftriaxone', form: DrugForm.injection, strength: '1 g',
  doseUnit: 'g', routes: ['IV', 'IM'], dispensingUnit: 'vial', sortOrder: 10,
);
const cefazolin = DrugProduct(
  id: 'dp_cez', genericName: 'Cefazolin', form: DrugForm.injection, strength: '1 g',
  doseUnit: 'g', routes: ['IV'], dispensingUnit: 'vial', sortOrder: 20,
);
const cefuroximeArchived = DrugProduct(
  id: 'dp_old', genericName: 'Cefuroxime', form: DrugForm.injection, strength: '750 mg',
  doseUnit: 'mg', routes: ['IV'], dispensingUnit: 'vial', isActive: false, sortOrder: 15,
);
const paracetamol = DrugProduct(
  id: 'dp_pct', genericName: 'Paracetamol', form: DrugForm.tablet, strength: '500 mg',
  doseUnit: 'mg', routes: ['PO'], dispensingUnit: 'tablet', maxDailyDose: 4000, sortOrder: 200,
);
const morphine = DrugProduct(
  id: 'dp_mor', code: 'DINJMORP1A', genericName: 'Morphine', brandName: 'Morphaject',
  form: DrugForm.injection, strength: '10 mg/mL (1 mL)', doseUnit: 'mg', routes: ['SC', 'IV', 'IM'],
  dispensingUnit: 'ampoule', isControlled: true, isHighAlert: true, storage: DrugStorage.locked,
  sortOrder: 250,
);
const tranexamic = DrugProduct(
  id: 'dp_txa', genericName: 'Tranexamic acid', form: DrugForm.injection, strength: '100 mg/mL (10 mL)',
  doseUnit: 'g', routes: ['IV'], dispensingUnit: 'ampoule', sortOrder: 500,
);
const paracetamolInfusion = DrugProduct(
  id: 'dp_pci', genericName: 'Paracetamol', form: DrugForm.infusion, strength: '1 g/100 mL',
  doseUnit: 'g', routes: ['IV'], dispensingUnit: 'bottle', maxDailyDose: 4, sortOrder: 210,
);
const formulary = [ceftriaxone, cefazolin, cefuroximeArchived, paracetamol, paracetamolInfusion, morphine, tranexamic];
const paracetamolDrug = Drug(
  id: 'drug_pct', name: 'Paracetamol', therapeuticClass: TherapeuticClass.analgesic,
  maxDailyDose: 4000, maxDailyDoseUnit: 'mg', indications: 'Pain and fever.',
  cautions: 'Hepatic impairment; under 50 kg.',
);

void main() {
  setUp(Get.reset);

  group('DrugProduct', () {
    test('labels itself by name, strength and form', () {
      expect(paracetamol.label, 'Paracetamol 500 mg tablet');
      expect(morphine.label, 'Morphine 10 mg/mL (1 mL) injection');
      expect(morphine.defaultRoute, 'SC');
    });

    test('gives its strength and form apart from its name, for an order to keep', () {
      expect(paracetamol.formulation, '500 mg tablet');
      expect(morphine.formulation, '10 mg/mL (1 mL) injection');
      const oxygen = DrugProduct(
        genericName: 'Oxygen', form: DrugForm.other, strength: '2 L/min',
        doseUnit: 'mL', dispensingUnit: 'cylinder',
      );
      expect(oxygen.formulation, '2 L/min'); // "other" has no noun
      expect(oxygen.label, 'Oxygen 2 L/min');
    });

    test('survives a round trip through its map, history included', () {
      final product = morphine.copyWith(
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
      final restored = DrugProduct.fromMap(product.toMap(), docId: 'dp_mor');
      expect(restored.label, morphine.label);
      expect(restored.code, 'DINJMORP1A');
      expect(restored.brandName, 'Morphaject');
      expect(restored.routes, ['SC', 'IV', 'IM']);
      expect(restored.isControlled, isTrue);
      expect(restored.isHighAlert, isTrue);
      expect(restored.storage, DrugStorage.locked);
      expect(restored.sortOrder, 250);
      expect(restored.history.single.action, 'create');
      expect(DrugProduct.fromMap(paracetamol.toMap()).maxDailyDose, 4000);
    });

    test('changesFrom lists what an edit changed', () {
      const after = DrugProduct(
        id: 'dp_pct', genericName: 'Paracetamol', form: DrugForm.tablet, strength: '500 mg',
        doseUnit: 'mg', routes: ['PO', 'PR'], dispensingUnit: 'tablet', maxDailyDose: 3000,
      );
      final changes = after.changesFrom(paracetamol);
      expect(changes.keys, unorderedEquals(['routes', 'maxDailyDose']));
      expect(changes['maxDailyDose'], {'from': 4000.0, 'to': 3000.0});
    });

    test('is the same product whatever the case of its name and strength', () {
      const shouting = DrugProduct(
        genericName: ' CEFTRIAXONE ', form: DrugForm.injection, strength: '1 G',
        doseUnit: 'g', routes: ['IV'], dispensingUnit: 'vial',
      );
      expect(shouting.identityKey, ceftriaxone.identityKey);
      expect(cefazolin.identityKey, isNot(ceftriaxone.identityKey));
    });
  });

  group('DrugFormulary.search', () {
    List<String> ids(String q) => [for (final p in DrugFormulary.search(q, formulary)) p.id];

    test('finds generic names that start with the query, in formulary order', () {
      expect(ids('cef'), ['dp_cef', 'dp_cez']);
      expect(ids('  PARA '), ['dp_pct', 'dp_pci']);
    });

    test('never offers an archived product', () {
      expect(ids('cefur'), isEmpty);
    });

    test('finds a brand name, an item code, a word inside the name, and a strength', () {
      expect(ids('morphaj'), ['dp_mor']);
      expect(ids('dinjmorp1a'), ['dp_mor']);
      expect(ids('acid'), ['dp_txa']);
      expect(ids('500 mg'), ['dp_pct'], reason: 'a strength finds that form, not its siblings');
    });

    test('offers nothing for an empty query, and respects the limit', () {
      expect(ids(''), isEmpty);
      expect(DrugFormulary.search('c', formulary, limit: 1).single.id, 'dp_cef');
    });

    test('ranks a name that starts with the query above one that merely contains it', () {
      const acetyl = DrugProduct(
        id: 'dp_acc', genericName: 'Acetylcysteine', form: DrugForm.injection, strength: '200 mg/mL',
        doseUnit: 'mg', routes: ['IV'], dispensingUnit: 'ampoule', sortOrder: 900,
      );
      const ascorbic = DrugProduct(
        id: 'dp_asc', genericName: 'Ascorbic acid', form: DrugForm.tablet, strength: '100 mg',
        doseUnit: 'mg', routes: ['PO'], dispensingUnit: 'tablet', sortOrder: 1,
      );
      final found = DrugFormulary.search('ac', [ascorbic, acetyl, tranexamic]);
      expect(found.map((p) => p.id), ['dp_acc', 'dp_asc', 'dp_txa']);
    });

    test('offered drops archived products; byId still resolves them', () {
      expect(DrugFormulary.offered(formulary).map((p) => p.id), isNot(contains('dp_old')));
      expect(DrugFormulary.byId('dp_old', formulary), cefuroximeArchived);
      expect(DrugFormulary.byId(null, formulary), isNull);
    });
  });

  group('MedicationOrder.drugProductId', () {
    MedicationOrder order({String? drugProductId, String? formulation}) => MedicationOrder(
          id: 'o1',
          patientId: 'p1',
          encounterId: 'e1',
          planId: 'plan1',
          medicationId: 'Ceftriaxone',
          medicationName: 'Ceftriaxone',
          dose: '2',
          unit: 'g',
          route: 'IV',
          startAt: DateTime(2026, 9, 11, 8),
          createdAt: DateTime(2026, 9, 11, 8),
          updatedAt: DateTime(2026, 9, 11, 8),
          drugProductId: drugProductId,
          formulation: formulation,
        );

    test('round-trips through the order map, with its formulation', () {
      final restored = MedicationOrder.fromMap(order(drugProductId: 'dp_cef', formulation: '1 g injection').toMap());
      expect(restored.drugProductId, 'dp_cef');
      expect(restored.formulation, '1 g injection');
      expect(restored.copyWith(dose: '1').formulation, '1 g injection');
    });

    test('is left out of the map for a drug prescribed by name', () {
      expect(order().toMap().containsKey('drugProductId'), isFalse);
      expect(order().toMap().containsKey('formulation'), isFalse);
      expect(MedicationOrder.fromMap(order().toMap()).drugProductId, isNull);
      expect(MedicationOrder.fromMap(order().toMap()).formulation, isNull);
    });

    test('copyWith keeps it, or clears it when asked', () {
      final linked = order(drugProductId: 'dp_cef');
      expect(linked.copyWith(dose: '1').drugProductId, 'dp_cef');
      expect(linked.copyWith(drugProductId: null).drugProductId, isNull);
    });
  });

  group('MockDatabaseService drug formulary', () {
    test('is seeded, in formulary order', () async {
      final db = MockDatabaseService();
      final products = await db.getDrugProductsStream().first;
      expect(products, isNotEmpty);
      expect(products.first.genericName, 'Ceftriaxone');
      expect(products.every((p) => p.id.isNotEmpty && p.isActive), isTrue);
    });

    test('adds and archives a product, and refuses the same product twice', () async {
      final db = MockDatabaseService();
      final id = await db.addDrugProduct(cefazolin.copyWith(id: ''));
      var products = await db.getDrugProductsStream().first;
      final added = products.firstWhere((p) => p.id == id);
      expect(added.label, 'Cefazolin 1 g injection');

      await db.updateDrugProduct(added.copyWith(isActive: false));
      products = await db.getDrugProductsStream().first;
      expect(products.firstWhere((p) => p.id == id).isActive, isFalse);

      await expectLater(
        db.addDrugProduct(const DrugProduct(
          genericName: 'cefazolin', form: DrugForm.injection, strength: '1 G',
          doseUnit: 'g', routes: ['IV'], dispensingUnit: 'vial',
        )),
        throwsStateError,
      );
      // The same drug in another strength is another product.
      await db.addDrugProduct(const DrugProduct(
        genericName: 'Cefazolin', form: DrugForm.injection, strength: '2 g',
        doseUnit: 'g', routes: ['IV'], dispensingUnit: 'vial',
      ));
    });
  });

  group('Drug', () {
    test('survives a round trip through its map, reference text included', () {
      final back = Drug.fromMap(paracetamolDrug.toMap());
      expect(back.name, 'Paracetamol');
      expect(back.therapeuticClass, TherapeuticClass.analgesic);
      expect(back.maxDailyDose, 4000);
      expect(back.maxDailyDoseUnit, 'mg');
      expect(back.info, [('Indications', 'Pain and fever.'), ('Cautions', 'Hepatic impairment; under 50 kg.')]);
    });

    test('says its ceiling in the plainest unit, and has none without one', () {
      expect(paracetamolDrug.maxDailyLabel, '4 g in 24 h');
      expect(const Drug(name: 'X', maxDailyDose: 2.5, maxDailyDoseUnit: 'mg').maxDailyLabel, '2.5 mg in 24 h');
      expect(const Drug(name: 'X').maxDailyLabel, isNull);
      expect(const Drug(name: 'X').toMap()['maxDailyDoseUnit'], isNull);
      expect(const Drug(name: 'X', indications: '  ').hasInfo, isFalse);
    });

    test('changesFrom lists what an edit changed', () {
      final edit = Drug(
        id: paracetamolDrug.id, name: 'Paracetamol', therapeuticClass: TherapeuticClass.antipyretic,
        maxDailyDose: 4, maxDailyDoseUnit: 'g', indications: 'Pain and fever.',
      );
      expect(edit.changesFrom(paracetamolDrug).keys,
          ['therapeuticClass', 'maxDailyDose', 'maxDailyDoseUnit', 'cautions']);
    });
  });

  group('DrugFormulary by drug', () {
    test('a drug found by name offers every form together, the chosen route first', () {
      expect([for (final p in DrugFormulary.search('para', formulary, preferredRoute: 'IV')) p.id], ['dp_pci', 'dp_pct']);
      expect([for (final p in DrugFormulary.search('1 g/100', formulary)) p.id], ['dp_pci']);
    });

    test('groups products under their drugs, in formulary order', () {
      final groups = DrugFormulary.groups(formulary, drugs: const [paracetamolDrug, Drug(name: 'Artesunate')]);
      expect(groups.map((g) => g.name), ['Ceftriaxone', 'Cefazolin', 'Paracetamol', 'Morphine', 'Tranexamic acid', 'Artesunate']);
      final pct = groups.firstWhere((g) => g.name == 'Paracetamol');
      expect(pct.drug, paracetamolDrug);
      expect(pct.products.map((p) => p.id), ['dp_pct', 'dp_pci']);
      expect(groups.last.products, isEmpty, reason: 'a drug with no forms yet still shows, last');
      expect(groups.firstWhere((g) => g.name == 'Morphine').isControlled, isTrue);
      expect(DrugFormulary.groups(formulary, includeArchived: true).map((g) => g.name), contains('Cefuroxime'));
      expect(DrugFormulary.groups(formulary).map((g) => g.name), isNot(contains('Cefuroxime')));
    });

    test("an order's ceiling is the drug's, in the form's own unit", () {
      expect(DrugFormulary.maxDailyFor(paracetamol, paracetamolDrug), 4000);
      expect(DrugFormulary.maxDailyFor(paracetamolInfusion, paracetamolDrug), 4);
      const inUnits = Drug(name: 'Paracetamol', maxDailyDose: 8, maxDailyDoseUnit: 'tablets');
      expect(DrugFormulary.maxDailyFor(paracetamolInfusion, inUnits), 4, reason: "tablets don't convert: the form's own");
      expect(DrugFormulary.maxDailyFor(morphine, null), isNull);
    });

    test('finds a product\'s drug by id, or else by name', () {
      expect(DrugFormulary.drugOf(paracetamol, const [paracetamolDrug]), paracetamolDrug);
      expect(DrugFormulary.drugOf(paracetamol.copyWith(drugId: 'drug_pct'), const [Drug(id: 'drug_pct', name: 'Renamed')])!.name,
          'Renamed');
      expect(DrugFormulary.drugOf(morphine, const [paracetamolDrug]), isNull);
    });
  });

  group('allergensByProduct', () {
    test("a product's allergens are its drug's and its own", () {
      final tags = DrugFormulary.allergensByProduct(
        [paracetamol.copyWith(drugId: 'drug_pct'), paracetamolInfusion.copyWith(drugId: 'drug_pct'), morphine],
        drugAllergens: {'drug_pct': ['paracetamol']},
        productAllergens: {'dp_pci': ['sulfites'], 'dp_gone': ['latex']},
      );
      expect(tags['dp_pct'], ['paracetamol']);
      expect(tags['dp_pci'], ['paracetamol', 'sulfites']);
      expect(tags.containsKey('dp_mor'), isFalse);
      expect(tags['dp_gone'], ['latex'], reason: "a product that hasn't loaded keeps its own tags");
    });
  });

  group('MockDatabaseService drugs', () {
    test("a drug's tags are its forms', and a form keeps only what it adds", () async {
      final db = MockDatabaseService();
      final pct = (await db.getDrugsStream().first).singleWhere((d) => d.name == 'Paracetamol');
      expect((await db.getDrugAllergensStream().first)[pct.id], ['paracetamol']);
      final infusion = (await db.getDrugProductsStream().first)
          .firstWhere((p) => p.drugId == pct.id && p.form == DrugForm.infusion);
      await db.setDrugProductAllergens(infusion.id, ['paracetamol', 'sulfites']);
      expect((await db.getDrugProductAllergensStream().first)[infusion.id], ['sulfites']);

      await db.setDrugAllergens(pct.id, ['paracetamol', 'sulfites']);
      expect((await db.getDrugProductAllergensStream().first)[infusion.id], isNull);
      await expectLater(db.setDrugAllergens(pct.id, ['nope']), throwsArgumentError);
    });

    test('every seeded product has its drug, and a drug its ceiling', () async {
      final db = MockDatabaseService();
      final products = await db.getDrugProductsStream().first;
      final drugs = await db.getDrugsStream().first;
      expect(products.every((p) => drugs.any((d) => d.id == p.drugId)), isTrue);
      final pct = drugs.singleWhere((d) => d.name == 'Paracetamol');
      expect(products.where((p) => p.drugId == pct.id), hasLength(2));
      expect(pct.maxDailyLabel, '4 g in 24 h');
    });

    test('a product saved by name joins its drug, or makes one', () async {
      final db = MockDatabaseService();
      final syrupId = await db.addDrugProduct(const DrugProduct(
        genericName: 'paracetamol', form: DrugForm.oralLiquid, strength: '120 mg/5 mL',
        doseUnit: 'mg', routes: ['PO'], dispensingUnit: 'bottle',
      ));
      final artId = await db.addDrugProduct(const DrugProduct(
        genericName: 'Artesunate', form: DrugForm.injection, strength: '60 mg',
        doseUnit: 'mg', routes: ['IV'], dispensingUnit: 'vial',
      ));
      final products = await db.getDrugProductsStream().first;
      final drugs = await db.getDrugsStream().first;
      final syrup = products.firstWhere((p) => p.id == syrupId);
      expect(syrup.genericName, 'Paracetamol');
      expect(syrup.drugId, drugs.singleWhere((d) => d.name == 'Paracetamol').id);
      expect(drugs.where((d) => d.name == 'Artesunate'), hasLength(1));
      expect(products.firstWhere((p) => p.id == artId).drugId, drugs.singleWhere((d) => d.name == 'Artesunate').id);
    });

    test('renaming a drug renames its forms, and a name may be used once', () async {
      final db = MockDatabaseService();
      final pct = (await db.getDrugsStream().first).singleWhere((d) => d.name == 'Paracetamol');
      await db.updateDrug(pct.copyWith(name: 'Acetaminophen', therapeuticClass: TherapeuticClass.antipyretic));
      final forms = (await db.getDrugProductsStream().first).where((p) => p.drugId == pct.id);
      expect(forms.map((p) => p.genericName).toSet(), {'Acetaminophen'});
      expect(forms.map((p) => p.therapeuticClass).toSet(), {TherapeuticClass.antipyretic});
      await expectLater(db.addDrug(const Drug(name: 'ACETAMINOPHEN')), throwsStateError);
    });
  });

  group('DrugDialog', () {
    Future<List<DrugEdit?>> pumpDialog(WidgetTester tester, {Drug? existing, Set<String> taken = const {}}) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final results = <DrugEdit?>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                results.add(await showDialog<DrugEdit>(
                  context: context,
                  builder: (_) => DrugDialog(existing: existing, takenNames: taken),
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

    Future<void> save(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('drug-save')));
      await tester.tap(find.byKey(const Key('drug-save')));
      await tester.pumpAndSettle();
    }

    testWidgets('adds a drug with its ceiling and what to know about it', (tester) async {
      final results = await pumpDialog(tester, taken: {'paracetamol'});
      await tester.enterText(find.byKey(const Key('drug-name')), 'Paracetamol');
      await save(tester);
      expect(find.text('Paracetamol is already in the formulary.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('drug-name')), 'Ibuprofen');
      await tester.enterText(find.byKey(const Key('drug-max-daily')), '2.4');
      await tester.tap(find.byKey(const Key('drug-max-unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('g').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('drug-contraindications')), 'Active GI bleeding.');
      await save(tester);

      final drug = results.single!.drug;
      expect(drug.name, 'Ibuprofen');
      expect(drug.maxDailyDose, 2.4);
      expect(drug.maxDailyDoseUnit, 'g');
      expect(drug.info, [('Contraindications', 'Active GI bleeding.')]);
      expect(results.single!.reason, isNull);
    });

    testWidgets('an edit needs a reason', (tester) async {
      final results = await pumpDialog(tester, existing: paracetamolDrug);
      await tester.enterText(find.byKey(const Key('drug-interactions')), 'Warfarin: INR rises with regular use.');
      await save(tester);
      expect(find.text('Give a reason for the change.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('drug-reason')), 'Pharmacy note');
      await save(tester);
      expect(results.single!.drug.id, 'drug_pct');
      expect(results.single!.drug.changesFrom(paracetamolDrug).keys, ['interactions']);
    });
  });

  group('DrugProductDialog for a drug', () {
    testWidgets('a form of a drug takes its name and leaves the class and ceiling to it', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      DrugProductEdit? result;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async => result = await showDialog<DrugProductEdit>(
                context: context,
                builder: (_) => const DrugProductDialog(drug: paracetamolDrug),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Add a form of Paracetamol'), findsOneWidget);
      expect(find.byKey(const Key('dp-generic')), findsNothing);
      expect(find.byKey(const Key('dp-max-daily')), findsNothing);

      await tester.enterText(find.byKey(const Key('dp-strength')), '120 mg/5 mL');
      await tester.enterText(find.byKey(const Key('dp-dispensing-unit')), 'bottle');
      await tester.tap(find.byKey(const Key('dp-route-PO')));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(result!.product.drugId, 'drug_pct');
      expect(result!.product.genericName, 'Paracetamol');
      expect(result!.product.therapeuticClass, TherapeuticClass.analgesic);
    });
  });

  group('DrugFormularyPanel', () {
    testWidgets('lists each drug once with its forms, its notes, and filters by form', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      // The mock database waits on real timers, which a widget test's clock
      // does not run.
      await tester.runAsync(() async {
        final pct = (await db.getDrugsStream().first).singleWhere((d) => d.name == 'Paracetamol');
        await db.updateDrug(Drug(
          id: pct.id, name: pct.name, therapeuticClass: TherapeuticClass.analgesic,
          maxDailyDose: pct.maxDailyDose, maxDailyDoseUnit: pct.maxDailyDoseUnit,
          indications: 'Mild to moderate pain; fever.', createdAt: pct.createdAt,
        ));
      });
      Get.put(PatientController(PatientRepository(db)));
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: DrugFormularyPanel()))));
      await tester.pumpAndSettle();

      final group = find.byKey(const ValueKey('drug-group-paracetamol'));
      expect(group, findsOneWidget);
      expect(find.descendant(of: group, matching: find.text('500 mg tablet')), findsOneWidget);
      expect(find.descendant(of: group, matching: find.text('1 g/100 mL infusion')), findsOneWidget);
      expect(find.textContaining('max 4 g in 24 h (all forms)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('drug-info-paracetamol')));
      await tester.pumpAndSettle();
      expect(find.text('Mild to moderate pain; fever.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('drug-filter')), 'infusion');
      await tester.pumpAndSettle();
      expect(find.text('500 mg tablet'), findsNothing);
      expect(find.text('1 g/100 mL infusion'), findsOneWidget);
      expect(find.byKey(const ValueKey('drug-group-ceftriaxone')), findsNothing);

      await tester.enterText(find.byKey(const Key('drug-filter')), '');
      await tester.tap(find.byKey(const Key('drug-class-analgesic')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('drug-group-ceftriaxone')), findsNothing);
      expect(group, findsOneWidget);
    });
  });

  group('DrugProductDialog', () {
    Future<List<DrugProductEdit?>> pumpDialog(
      WidgetTester tester, {
      DrugProduct? existing,
      Set<String> taken = const {},
    }) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final results = <DrugProductEdit?>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                results.add(await showDialog<DrugProductEdit>(
                  context: context,
                  builder: (_) => DrugProductDialog(existing: existing, takenKeys: taken),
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

    Future<void> save(WidgetTester tester) async {
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    }

    testWidgets('adds a tablet with its routes, the first ticked being the default', (tester) async {
      final results = await pumpDialog(tester);
      await tester.enterText(find.byKey(const Key('dp-generic')), 'Ibuprofen');
      await tester.enterText(find.byKey(const Key('dp-strength')), '400 mg');
      await tester.enterText(find.byKey(const Key('dp-dispensing-unit')), 'tablet');
      await tester.tap(find.byKey(const Key('dp-route-PR')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('dp-route-PO')));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('dp-max-daily')), '2400');
      await save(tester);

      expect(find.byType(DrugProductDialog), findsNothing);
      final product = results.single!.product;
      expect(product.label, 'Ibuprofen 400 mg tablet');
      expect(product.routes, ['PR', 'PO']);
      expect(product.defaultRoute, 'PR');
      expect(product.maxDailyDose, 2400);
      expect(results.single!.reason, isNull);
    });

    testWidgets('needs a route', (tester) async {
      await pumpDialog(tester);
      await tester.enterText(find.byKey(const Key('dp-generic')), 'Ibuprofen');
      await tester.enterText(find.byKey(const Key('dp-strength')), '400 mg');
      await tester.enterText(find.byKey(const Key('dp-dispensing-unit')), 'tablet');
      await save(tester);
      expect(find.text('Choose at least one route.'), findsOneWidget);
      expect(find.byType(DrugProductDialog), findsOneWidget);
    });

    testWidgets('refuses a product already in the formulary', (tester) async {
      await pumpDialog(tester, taken: {paracetamol.identityKey});
      await tester.enterText(find.byKey(const Key('dp-generic')), 'paracetamol');
      await tester.enterText(find.byKey(const Key('dp-strength')), '500 MG');
      await tester.enterText(find.byKey(const Key('dp-dispensing-unit')), 'tablet');
      await tester.tap(find.byKey(const Key('dp-route-PO')));
      await save(tester);
      expect(find.textContaining('already in the formulary'), findsOneWidget);
    });

    testWidgets('an edit needs a reason, and keeps the product\'s id', (tester) async {
      final results = await pumpDialog(tester, existing: morphine);
      await tester.enterText(find.byKey(const Key('dp-pack-size')), '10');
      await save(tester);
      expect(find.text('Give a reason for the change.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('dp-reason')), 'Supplier now ships boxes of ten');
      await save(tester);
      final edit = results.single!;
      expect(edit.product.id, 'dp_mor');
      expect(edit.product.routes, ['SC', 'IV', 'IM']);
      expect(edit.product.changesFrom(morphine).keys, ['packSize']);
      expect(edit.reason, 'Supplier now ships boxes of ten');
    });
  });

  group('Prescribing from the formulary', () {
    Future<List<MedicationOrder>> pumpForm(WidgetTester tester, {List<Drug>? drugs}) async {
      // The form reads the chart's medications through PatientScope, so the
      // registry has to exist the way it does in the app.
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      Get.put<PatientRepository>(PatientRepository(db));
      Get.put(PatientSessionRegistry());
      addTearDown(Get.reset);

      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final submitted = <MedicationOrder>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: UnifiedMedicationFormDialog(
            patientId: 'p1',
            encounterId: 'e1',
            planId: 'plan1',
            drugProducts: formulary,
            drugs: drugs,
            onSubmit: (order, {changes, adjustmentReason}) => submitted.add(order),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return submitted;
    }

    Future<void> pick(WidgetTester tester, String query, String productId) async {
      await tester.enterText(find.byKey(const Key('med-name')), query);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('drug-option-$productId')));
      await tester.pumpAndSettle();
    }

    /// Picks [option] from the dropdown keyed [fieldKey].
    Future<void> choose(WidgetTester tester, String fieldKey, String option) async {
      await tester.tap(find.byKey(Key(fieldKey)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
    }

    /// Chooses once daily, then activates: the form chooses no frequency
    /// for the prescriber.
    Future<void> activate(WidgetTester tester) async {
      await choose(tester, 'med-frequency', 'QD — Once daily (morning)');
      await tester.tap(find.text('Activate Medication Order'));
      await tester.pumpAndSettle();
    }

    testWidgets('picking a product names it, prefills it and links the order to it', (tester) async {
      final submitted = await pumpForm(tester);
      await pick(tester, 'cef', 'dp_cef');

      // The name is the drug; the product's strength and form sit beside it.
      expect(tester.widget<TextFormField>(find.byKey(const Key('med-name'))).controller!.text, 'Ceftriaxone');
      expect(find.text('From the formulary: 1 g injection'), findsOneWidget);
      expect(find.byKey(const ValueKey('drug-option-dp_cez')), findsNothing);

      await activate(tester);
      final order = submitted.single;
      expect(order.drugProductId, 'dp_cef');
      expect(order.medicationName, 'Ceftriaxone');
      expect(order.formulation, '1 g injection');
      expect(order.genericName, 'Ceftriaxone');
      expect(order.formattedRegimen, startsWith('Ceftriaxone 1 g IV'));
      expect(order.unit, 'g');
      expect(order.route, 'IV');
    });

    testWidgets('a controlled, high-alert product says so, and takes its default route', (tester) async {
      final submitted = await pumpForm(tester);
      await pick(tester, 'morph', 'dp_mor');
      expect(find.textContaining('Controlled drug'), findsOneWidget);
      expect(find.textContaining('High-alert medicine'), findsOneWidget);

      await activate(tester);
      expect(submitted.single.route, 'SC');
      expect(submitted.single.unit, 'mg');
    });

    testWidgets('changing the name after a pick unlinks the product', (tester) async {
      final submitted = await pumpForm(tester);
      await pick(tester, 'cef', 'dp_cef');
      await tester.enterText(find.byKey(const Key('med-name')), 'Ceftriaxone 1 g injection (own supply)');
      await tester.pumpAndSettle();
      expect(find.textContaining('Not in the formulary'), findsOneWidget);

      await activate(tester);
      expect(submitted.single.drugProductId, isNull);
      expect(submitted.single.genericName, isNull);
      expect(submitted.single.formulation, isNull);
      expect(submitted.single.medicationName, 'Ceftriaxone 1 g injection (own supply)');
    });

    // A preset linked only when one product had its exact name: "Morphine"
    // or "Paracetamol" with two forms, and "Heparin Infusion" with none,
    // were prescribed unlinked, so a high-alert drug was charted with no
    // witness. The preset names its drug and is matched by its route.
    /// Taps the preset [name], scrolling the row of presets to it.
    Future<void> tapPreset(WidgetTester tester, String name) async {
      final row = find
          .byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.right)
          .first;
      final chip = find.widgetWithText(ChoiceChip, name);
      await tester.scrollUntilVisible(chip, 150, scrollable: row);
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }

    testWidgets('a preset links its drug\'s product given by its route', (tester) async {
      await pumpForm(tester);
      await tapPreset(tester, 'Paracetamol');
      expect(find.text('From the formulary: 1 g/100 mL infusion'), findsOneWidget,
          reason: 'IV paracetamol is the infusion, not the tablet');

      await tapPreset(tester, 'Morphine');
      expect(find.textContaining('Controlled drug'), findsOneWidget);
      expect(find.textContaining('High-alert medicine'), findsOneWidget);
    });

    testWidgets('a preset named for an infusion links the drug it is', (tester) async {
      const heparin = DrugProduct(
        id: 'dp_hep', genericName: 'Heparin', form: DrugForm.injection, strength: '5000 units/mL (5 mL)',
        doseUnit: 'units', routes: ['IV', 'SC'], dispensingUnit: 'vial', isHighAlert: true, sortOrder: 300,
      );
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      Get.put<PatientRepository>(PatientRepository(db));
      Get.put(PatientSessionRegistry());
      addTearDown(Get.reset);
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: UnifiedMedicationFormDialog(
            patientId: 'p1',
            encounterId: 'e1',
            planId: 'plan1',
            drugProducts: const [...formulary, heparin],
            onSubmit: (order, {changes, adjustmentReason}) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tapPreset(tester, 'Heparin Infusion');
      expect(tester.widget<TextFormField>(find.byKey(const Key('med-name'))).controller!.text, 'Heparin Infusion');
      expect(find.textContaining('High-alert medicine'), findsOneWidget);
    });

    testWidgets('a drug not in the formulary is still prescribed by name', (tester) async {
      final submitted = await pumpForm(tester);
      await tester.enterText(find.byKey(const Key('med-name')), 'Artesunate');
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsNothing);
      expect(find.textContaining('Not in the formulary'), findsOneWidget);

      // Typed by name, so nothing is prefilled: the prescriber gives the rest.
      await tester.enterText(find.byKey(const Key('med-dose')), '120');
      await choose(tester, 'med-unit', 'mg');
      await choose(tester, 'med-route', 'IV');
      await activate(tester);
      expect(submitted.single.medicationName, 'Artesunate');
      expect(submitted.single.drugProductId, isNull);
    });

    testWidgets('a preset chip prescribes by name, dropping an earlier pick', (tester) async {
      final submitted = await pumpForm(tester);
      await pick(tester, 'cef', 'dp_cef');
      await tester.tap(find.widgetWithText(ChoiceChip, 'Omeprazole'));
      await tester.pumpAndSettle();

      await activate(tester);
      expect(submitted.single.medicationName, 'Omeprazole');
      expect(submitted.single.drugProductId, isNull);
    });

    testWidgets("the options show each drug once, and the picked drug's forms switch in place", (tester) async {
      final submitted = await pumpForm(tester);
      await tester.enterText(find.byKey(const Key('med-name')), 'para');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('drug-option-heading-paracetamol')), findsOneWidget);
      expect(find.byKey(const ValueKey('drug-option-dp_pct')), findsOneWidget);
      expect(find.byKey(const ValueKey('drug-option-dp_pci')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('drug-option-dp_pct')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('drug-form-dp_pct')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('drug-form-dp_pci')));
      await tester.pumpAndSettle();
      expect(find.text('From the formulary: 1 g/100 mL infusion'), findsOneWidget);

      await activate(tester);
      expect(submitted.single.drugProductId, 'dp_pci');
      expect(submitted.single.route, 'IV');
      expect(submitted.single.unit, 'g');
    });

    testWidgets("a dose past the drug's 24-hour ceiling says so as it is typed", (tester) async {
      await pumpForm(tester, drugs: const [paracetamolDrug]);
      await pick(tester, 'parac', 'dp_pct'); // 500 mg
      await choose(tester, 'med-frequency', 'QD — Once daily (morning)');
      expect(find.byKey(const Key('daily-total-banner')), findsNothing, reason: 'one order, under the ceiling');

      await tester.enterText(find.byKey(const Key('med-dose')), '5000');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('daily-total-banner')), findsOneWidget);
      expect(find.textContaining('Paracetamol: 5 g in 24 h, over the 4 g maximum'), findsOneWidget);
    });

    testWidgets('picking a simple product auto-fills dose from strength', (tester) async {
      final submitted = await pumpForm(tester);
      await pick(tester, 'parac', 'dp_pct'); // Paracetamol 500 mg tablet
      await activate(tester);
      expect(submitted.single.dose, '500');
      expect(submitted.single.unit, 'mg');
    });

    testWidgets('picking a concentration product computes total dose', (tester) async {
      final submitted = await pumpForm(tester);
      await pick(tester, 'morph', 'dp_mor'); // Morphine 10 mg/mL (1 mL)
      await activate(tester);
      expect(submitted.single.dose, '10');
      expect(submitted.single.unit, 'mg');
    });
  });

  group('DrugProduct.parseStrength', () {
    test('returns dose for simple strength matching doseUnit', () {
      final r = DrugProduct.parseStrength('500 mg', 'mg');
      expect(r, isNotNull);
      expect(r!.dose, '500');
      expect(r.unit, 'mg');
      expect(r.diluentVolumeMl, isNull);
    });

    test('handles decimal doses', () {
      final r = DrugProduct.parseStrength('2.5 mg', 'mg');
      expect(r, isNotNull);
      expect(r!.dose, '2.5');
    });

    test('parses infusion concentration with diluent volume', () {
      final r = DrugProduct.parseStrength('500 mg/100 mL', 'mg');
      expect(r, isNotNull);
      expect(r!.dose, '500');
      expect(r.unit, 'mg');
      expect(r.diluentVolumeMl, 100);
    });

    test('parses g-based infusion concentration', () {
      final r = DrugProduct.parseStrength('1 g/100 mL', 'g');
      expect(r, isNotNull);
      expect(r!.dose, '1');
      expect(r.unit, 'g');
      expect(r.diluentVolumeMl, 100);
    });

    test('computes total dose for concentration with volume', () {
      final r = DrugProduct.parseStrength('40 mg/mL (2 mL)', 'mg');
      expect(r, isNotNull);
      expect(r!.dose, '80');
      expect(r.unit, 'mg');
      expect(r.diluentVolumeMl, isNull);
    });

    test('returns primary ingredient dose for compound', () {
      final r = DrugProduct.parseStrength('500 mg + 125 mg', 'mg');
      expect(r, isNotNull);
      expect(r!.dose, '500');
      expect(r.unit, 'mg');
      expect(r.diluentVolumeMl, isNull);
    });

    test('parses dual-unit notation', () {
      final r = DrugProduct.parseStrength('600 mg (1 MU)', 'mg');
      expect(r, isNotNull);
      expect(r!.dose, '600');
      expect(r.unit, 'mg');
    });

    test('returns null when parsed unit does not match doseUnit', () {
      expect(DrugProduct.parseStrength('500 mg', 'g'), isNull);
      expect(DrugProduct.parseStrength('1 g', 'mg'), isNull);
    });

    test('parses per-dose inhaler strengths as puffs', () {
      final r = DrugProduct.parseStrength('100 mcg/dose', 'puffs');
      expect(r, isNotNull);
      expect(r!.dose, '100');
      expect(r.unit, 'puffs');
    });

    test('parses per-actuation nasal spray strengths', () {
      final r = DrugProduct.parseStrength('50 mcg/actuation', 'puffs');
      expect(r, isNotNull);
      expect(r!.dose, '50');
      expect(r.unit, 'puffs');
    });

    test('returns null for empty or whitespace-only strength', () {
      expect(DrugProduct.parseStrength('', 'mg'), isNull);
      expect(DrugProduct.parseStrength('   ', 'mg'), isNull);
    });

    test('returns null for unrecognized formats', () {
      expect(DrugProduct.parseStrength('as needed', 'mg'), isNull);
      expect(DrugProduct.parseStrength('PRN', 'mg'), isNull);
    });
  });

  group('TherapeuticClass', () {
    test('round-trips through toMap/fromMap', () {
      final p = DrugProduct(
        id: 'tc-1',
        genericName: 'Test Drug',
        form: DrugForm.tablet,
        strength: '250 mg',
        dispensingUnit: 'tablet',
        doseUnit: 'mg',
        routes: ['PO'],
        therapeuticClass: TherapeuticClass.antibiotic,
      );
      final restored = DrugProduct.fromMap(p.toMap());
      expect(restored.therapeuticClass, TherapeuticClass.antibiotic);
    });

    test('defaults to other when missing from map', () {
      final map = DrugProduct(
        id: 'tc-2',
        genericName: 'Test Drug',
        form: DrugForm.tablet,
        strength: '250 mg',
        dispensingUnit: 'tablet',
        doseUnit: 'mg',
        routes: ['PO'],
      ).toMap()..remove('therapeuticClass');
      final restored = DrugProduct.fromMap(map);
      expect(restored.therapeuticClass, TherapeuticClass.other);
    });
  });

  group('Route-aware search', () {
    late List<DrugProduct> products;

    setUp(() {
      products = [
        DrugProduct(id: 'm-tab', genericName: 'Morphine', form: DrugForm.tablet, strength: '10 mg',
            dispensingUnit: 'tablet', doseUnit: 'mg', routes: ['PO'], therapeuticClass: TherapeuticClass.analgesic),
        DrugProduct(id: 'm-iv', genericName: 'Morphine', form: DrugForm.injection, strength: '10 mg/mL (1 mL)',
            dispensingUnit: 'ampoule', doseUnit: 'mg', routes: ['IV'], therapeuticClass: TherapeuticClass.analgesic),
        DrugProduct(id: 'p-tab', genericName: 'Paracetamol', form: DrugForm.tablet, strength: '500 mg',
            dispensingUnit: 'tablet', doseUnit: 'mg', routes: ['PO'], therapeuticClass: TherapeuticClass.analgesic),
      ];
    });

    test('ranks preferred-route products above same-name non-matching route', () {
      final results = DrugFormulary.search('morph', products, preferredRoute: 'IV');
      expect(results.first.id, 'm-iv');
      expect(results.last.id, 'm-tab');
    });

    test('falls back to alphabetical when no preferred route given', () {
      final results = DrugFormulary.search('morph', products);
      expect(results.length, 2);
    });

    test('preferred route does not exclude non-matching products', () {
      final results = DrugFormulary.search('para', products, preferredRoute: 'IV');
      expect(results.single.id, 'p-tab');
    });
  });
}
