import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/drug_product.dart';
import 'package:icrc_fieldhospital/data/models/outpatient_clinic.dart';
import 'package:icrc_fieldhospital/data/models/opd_quick_order.dart';
import 'package:icrc_fieldhospital/data/models/preset_dose_guard.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

/// A clinic's quick orders live in its jsonb (outpatient_clinics
/// .quick_orders), camelCase inside, as the seed writes them.
void main() {
  const amoxicillin = OpdQuickOrder(
    id: 'amoxicillin-500',
    kind: OpdQuickOrderKind.medication,
    group: 'Antibiotics',
    label: 'Amoxicillin 500 mg',
    detail: 'PO TDS × 5 days (15 caps)',
    drug: 'Amoxicillin',
    dose: '500 mg',
    route: 'PO',
    frequency: 'TID',
    duration: '5 days',
    cautions: {PresetCaution.notInPregnancy},
  );
  const cbc = OpdQuickOrder(
    id: 'cbc',
    kind: OpdQuickOrderKind.laboratory,
    group: 'Labs',
    label: 'Full Blood Count (CBC)',
    detail: 'Hematology routine workup',
    tests: ['Complete Blood Count (CBC)'],
  );
  const chest = OpdQuickOrder(
    id: 'cxr',
    kind: OpdQuickOrderKind.radiology,
    group: 'Imaging',
    label: 'Chest X-Ray (PA view)',
    modality: 'X-Ray',
    bodySite: 'Chest (PA view)',
  );

  group('round trip', () {
    for (final q in [amoxicillin, cbc, chest]) {
      test('${q.kind.name} survives toMap / fromMap and JSON', () {
        final back = OpdQuickOrder.fromMap(
          jsonDecode(jsonEncode(q.toMap())) as Map<String, dynamic>,
        );
        expect(back.toMap(), q.toMap());
      });
    }

    test('writes the keys the seed uses, and only its kind\'s', () {
      expect(amoxicillin.toMap(), {
        'id': 'amoxicillin-500',
        'kind': 'medication',
        'group': 'Antibiotics',
        'label': 'Amoxicillin 500 mg',
        'detail': 'PO TDS × 5 days (15 caps)',
        'drug': 'Amoxicillin',
        'drugProductId': null,
        'dose': '500 mg',
        'route': 'PO',
        'frequency': 'TID',
        'duration': '5 days',
        'indication': null,
        'cautions': ['notInPregnancy'],
      });
      expect(cbc.toMap().keys, containsAll(['tests']));
      expect(cbc.toMap().keys, isNot(contains('dose')));
      expect(chest.toMap(), containsPair('bodySite', 'Chest (PA view)'));
      expect(chest.toMap().keys, isNot(contains('tests')));
    });
  });

  group('lenient parse', () {
    test('missing keys are empty, unknown cautions ignored', () {
      final q = OpdQuickOrder.fromMap({
        'kind': 'medication',
        'label': 'Paracetamol 1 g',
        'cautions': ['notInPregnancy', 'someFutureCaution', 3],
        'tests': 'not a list',
      });
      expect(q.id, 'paracetamol-1-g');
      expect(q.group, '');
      expect(q.detail, '');
      expect(q.dose, isNull);
      expect(q.opensForm, isTrue, reason: 'no dose: the order form opens');
      expect(q.cautions, {PresetCaution.notInPregnancy});
      expect(q.tests, isEmpty);
      expect(q.drugName, 'Paracetamol 1 g');
    });

    test('blank strings are null', () {
      final q = OpdQuickOrder.fromMap({
        'id': 'x',
        'kind': 'medication',
        'label': 'X',
        'dose': '  ',
        'drugProductId': '',
      });
      expect(q.dose, isNull);
      expect(q.drugProductId, isNull);
    });

    test('a list leaves out what it cannot read', () {
      final list = OpdQuickOrder.listFrom([
        amoxicillin.toMap(),
        'junk',
        {'kind': 'surgery', 'label': 'Not a quick order kind'},
        {'kind': 'laboratory'},
        cbc.toMap(),
      ]);
      expect(list.map((q) => q.id), ['amoxicillin-500', 'cbc']);
      expect(OpdQuickOrder.listFrom(null), isEmpty);
      expect(OpdQuickOrder.listFrom({'not': 'a list'}), isEmpty);
      expect(OpdQuickOrder.listFrom(jsonEncode([chest.toMap()])).single.id, 'cxr');
    });
  });

  test('newId is unique within the clinic', () {
    expect(OpdQuickOrder.newId('Amoxicillin 500 mg'), 'amoxicillin-500-mg');
    expect(
      OpdQuickOrder.newId('Amoxicillin 500 mg', ['amoxicillin-500-mg', 'amoxicillin-500-mg-2']),
      'amoxicillin-500-mg-3',
    );
    expect(OpdQuickOrder.newId('  '), 'quick-order');
  });

  test('copyWith can clear a field', () {
    final q = amoxicillin.copyWith(dose: null, label: 'Amoxicillin');
    expect(q.dose, isNull);
    expect(q.label, 'Amoxicillin');
    expect(q.route, 'PO');
  });

  group('the formulary', () {
    const tablet = DrugProduct(
      id: 'dp-amox',
      genericName: 'Amoxicillin',
      form: DrugForm.capsule,
      strength: '500 mg',
      doseUnit: 'mg',
      routes: ['PO'],
      dispensingUnit: 'capsule',
    );

    test('by the drug\'s name, when no product is named', () {
      expect(amoxicillin.formularyMatch(const [tablet]).listed, isTrue);
      expect(amoxicillin.formularyMatch(const []).listed, isFalse);
      expect(
        amoxicillin.formularyMatch([tablet.copyWith(isActive: false)]).listed,
        isFalse,
        reason: 'an archived product is not offered',
      );
    });

    test('by the product, when one is named', () {
      final named = amoxicillin.copyWith(drugProductId: 'dp-amox');
      expect(named.formularyMatch(const [tablet]).product?.id, 'dp-amox');
      expect(amoxicillin.copyWith(drugProductId: 'gone').formularyMatch(const [tablet]).listed, isFalse);
    });

    test('a test or a study is not a drug', () {
      expect(cbc.formularyMatch(const []).listed, isTrue);
      expect(chest.formularyMatch(const []).listed, isTrue);
    });
  });

  group('a new clinic starts with the default quick orders', () {
    test("the app's list is the server's opd_default_quick_orders()", () {
      final sql = File(
        'supabase/migrations/20261119100000_new_clinics_start_with_quick_orders.sql',
      ).readAsStringSync();
      final start = sql.indexOf(r'$seed$[') + r'$seed$'.length;
      final end = sql.indexOf(r']$seed$') + 1;
      expect(
        jsonDecode(OpdQuickOrder.defaultsJson),
        jsonDecode(sql.substring(start, end)),
      );
    });

    test('all fourteen parse, a dose-less paracetamol opens the form', () {
      final d = OpdQuickOrder.defaults;
      expect(d, hasLength(14));
      expect(d.map((q) => q.id).toSet(), hasLength(14));
      expect(d.firstWhere((q) => q.id == 'paracetamol-1000').opensForm, isTrue);
    });

    test('the mock seeds a clinic created without any, and keeps a chosen list', () async {
      final db = MockDatabaseService();
      OutpatientClinic clinic(String name, List<OpdQuickOrder> q) => OutpatientClinic(
            id: '',
            name: name,
            code: name,
            availableDays: const [1],
            startTime: '08:00',
            endTime: '14:00',
            createdAt: DateTime(2026, 10, 6),
            quickOrders: q,
          );
      final seeded = await db.addOutpatientClinic(clinic('New', const []));
      final chosen = await db.addOutpatientClinic(
        clinic('Own', [OpdQuickOrder.defaults.first]),
      );
      final all = await db.getOutpatientClinicsStream().first;
      expect(all.firstWhere((c) => c.id == seeded).quickOrders, hasLength(14));
      expect(all.firstWhere((c) => c.id == chosen).quickOrders, hasLength(1));
    });
  });
}
