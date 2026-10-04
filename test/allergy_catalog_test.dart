import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/allergen_catalog.dart';
import 'package:icrc_fieldhospital/data/models/drug_product.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/drug_formulary_panel.dart';

void main() {
  final catalog = AllergyCatalog.seeded;

  group('lineage', () {
    test('an ingredient climbs through its classes', () {
      expect(catalog.lineage('amoxicillin'), ['amoxicillin', 'penicillins', 'beta_lactams']);
      expect(catalog.lineage('morphine'), ['morphine', 'opioids_morphinan', 'opioids']);
    });

    test('something with no class is its own lineage', () {
      expect(catalog.lineage('paracetamol'), ['paracetamol']);
      expect(catalog.lineage('latex'), ['latex']);
    });

    test('an unknown code is just itself', () {
      expect(catalog.lineage('not_a_code'), ['not_a_code']);
    });
  });

  group('resolveCodes', () {
    test('brands and combination names find every ingredient', () {
      expect(catalog.resolveCodes('Augmentin'), {'amoxicillin', 'clavulanic_acid'});
      expect(catalog.resolveCodes('Co-trimoxazole'), {'sulfamethoxazole', 'trimethoprim'});
    });

    test('what patients say finds the class', () {
      expect(catalog.resolveCodes('Sulfa'), {'sulfonamide_antibiotics'});
      expect(catalog.resolveCodes('penicillin - anaphylaxis'), {'penicillins'});
      expect(catalog.resolveCodes('NSAIDs'), {'nsaids'});
      expect(catalog.resolveCodes('opiates'), {'opioids'});
    });

    test('a class named alongside a member is the class', () {
      expect(catalog.resolveCodes('Fluoroquinolones (Ciprofloxacin)'), {'fluoroquinolones'});
    });

    test('without collapsing, both are kept', () {
      expect(
        catalog.resolveCodes('Fluoroquinolones (Ciprofloxacin)', collapse: false),
        {'fluoroquinolones', 'ciprofloxacin'},
      );
    });

    test('whole words only', () {
      // "cat" is dander; "catheter" is not.
      expect(catalog.resolveCodes('catheter'), isEmpty);
      // "nut" is tree nuts; "peanut" is peanut.
      expect(catalog.resolveCodes('peanut'), {'peanut'});
      // "steroid" is corticosteroids; "non-steroidal" is an NSAID.
      expect(catalog.resolveCodes('non-steroidal anti-inflammatory'), {'nsaids'});
    });

    test('plurals match', () {
      expect(catalog.resolveCodes('eggs'), {'egg'});
      expect(catalog.resolveCodes('cephalosporins'), {'cephalosporins'});
    });

    test('nothing to find is empty', () {
      expect(catalog.resolveCodes(''), isEmpty);
      expect(catalog.resolveCodes(null), isEmpty);
      expect(catalog.resolveCodes('NKDA'), isEmpty);
    });
  });

  group('codesForDrug', () {
    final tagged = AllergyCatalog(
      allergens: kAllergenSeed,
      crossRules: kCrossReactivitySeed,
      productAllergens: const {'dp_1': ['ceftriaxone']},
    );

    test('a tagged product is its tags', () {
      expect(tagged.codesForDrug(drugProductId: 'dp_1', names: ['Anything']), {'ceftriaxone'});
    });

    test('an untagged or off-formulary drug is what its names say', () {
      expect(tagged.codesForDrug(drugProductId: 'dp_9', names: ['Augmentin 625']),
          {'amoxicillin', 'clavulanic_acid'});
      expect(tagged.codesForDrug(names: ['Rocephin', null]), {'ceftriaxone'});
    });
  });

  test('search finds by name and synonym, prefixes first', () {
    expect(catalog.search('amox').first.code, 'amoxicillin');
    expect(catalog.search('epinephrine').map((a) => a.code), contains('adrenaline'));
    expect(catalog.search('  '), isEmpty);
  });

  test('describe names the class', () {
    expect(catalog.describe('amoxicillin'), 'Amoxicillin (Penicillins)');
    expect(catalog.describe('paracetamol'), 'Paracetamol');
  });

  test('Allergen round-trips through its map', () {
    final a = catalog.byCode('penicillins')!;
    final back = Allergen.fromMap(a.toMap());
    expect(back.code, a.code);
    expect(back.parentCode, a.parentCode);
    expect(back.classEffect, isTrue);
    expect(back.synonyms, a.synonyms);
    expect(back.kind, AllergenKind.drugClass);
  });

  group('the mock database', () {
    test('seeds the catalog and tags its formulary', () async {
      final db = MockDatabaseService();
      expect(await db.getAllergensStream().first, hasLength(kAllergenSeed.length));
      // 20261113100000 moved the seeded tags onto the drugs.
      final drugs = await db.getDrugsStream().first;
      final tags = await db.getDrugAllergensStream().first;
      expect(tags[drugs.singleWhere((d) => d.name == 'Ceftriaxone').id], ['ceftriaxone']);
      expect(tags[drugs.singleWhere((d) => d.name == 'Morphine').id], ['morphine']);
      expect(await db.getDrugProductAllergensStream().first, isEmpty);
    });

    test('replaces a product\'s tags and refuses an unknown code', () async {
      final db = MockDatabaseService();
      // Ceftriaxone is the drug's; the product keeps what it adds.
      await db.setDrugProductAllergens('dp_1', ['ceftriaxone', 'sulfites']);
      expect((await db.getDrugProductAllergensStream().first)['dp_1'], ['sulfites']);
      await expectLater(db.setDrugProductAllergens('dp_1', ['nope']), throwsArgumentError);
    });

    test('refuses a duplicate code and a loop', () async {
      final db = MockDatabaseService();
      await expectLater(
        db.addAllergen(const Allergen(code: 'latex', name: 'Latex again', kind: AllergenKind.material)),
        throwsStateError,
      );
      final penicillins = (await db.getAllergensStream().first).firstWhere((a) => a.code == 'penicillins');
      await expectLater(db.updateAllergen(penicillins.copyWith(parentCode: 'amoxicillin')), throwsStateError);
    });
  });

  group('DrugProductDialog', () {
    testWidgets('suggests the ingredients the name says and returns the tags', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      DrugProductEdit? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showDialog<DrugProductEdit>(
                context: context,
                builder: (_) => DrugProductDialog(catalog: catalog),
              );
            },
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('dp-generic')), 'Amoxicillin + clavulanic acid');
      await tester.enterText(find.byKey(const Key('dp-strength')), '500 mg + 125 mg');
      await tester.enterText(find.byKey(const Key('dp-dispensing-unit')), 'tablet');
      await tester.pump();
      expect(find.text('None tagged: allergies will be matched on the name only.'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('dp-allergen-suggest')));
      await tester.tap(find.byKey(const Key('dp-allergen-suggest')));
      await tester.pump();
      expect(find.byKey(const Key('dp-allergen-amoxicillin')), findsOneWidget);
      expect(find.byKey(const Key('dp-allergen-clavulanic_acid')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('dp-route-PO')));
      await tester.tap(find.byKey(const Key('dp-route-PO')));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.product.genericName, 'Amoxicillin + clavulanic acid');
      expect(result!.allergenCodes, unorderedEquals(['amoxicillin', 'clavulanic_acid']));
      expect(result!.product.form, DrugForm.tablet);
    });
  });
}
