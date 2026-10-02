import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/models/order_duplicates.dart';

/// The order and plan form never carries the same order twice (stageOrder),
/// and asks before starting a medicine the patient is still on
/// (duplicateOrders).
final _now = DateTime.utc(2026, 10, 2, 8);

ClinicalAction _order(String id, ActionCategory category, Map<String, dynamic> fields) =>
    parseClinicalActionFromMap({
      'id': id,
      'patientId': 'p1',
      'encounterId': 'e1',
      'planId': 'plan1',
      'actionCategory': category.name,
      'createdAt': '2026-10-02T06:00:00.000Z',
      'updatedAt': '2026-10-02T06:00:00.000Z',
      ...fields,
    });

LabActionOrder _lab(List<String> tests, {String id = ''}) =>
    _order(id, ActionCategory.laboratory, {'status': 'requested', 'tests': tests}) as LabActionOrder;

MedicationOrder _drug(
  String name, {
  String id = '',
  String route = 'IV',
  String? productId,
  MedicationOrderStatus status = MedicationOrderStatus.active,
}) =>
    MedicationOrder(
      id: id,
      patientId: 'p1',
      encounterId: 'e1',
      planId: 'plan1',
      medicationId: name,
      medicationName: name,
      drugProductId: productId,
      dose: '1',
      unit: 'g',
      route: route,
      status: status,
      startAt: _now,
      createdAt: _now,
      updatedAt: _now,
    );

MedicationActionOrder _start(MedicationOrder o) => MedicationActionOrder.fromMedicationOrder(o);

MedicationActionOrder _change(String orderType, MedicationOrder o) => MedicationActionOrder(
      id: o.id,
      patientId: 'p1',
      encounterId: 'e1',
      planId: '',
      createdAt: _now,
      updatedAt: _now,
      orderType: orderType,
      medication: o.medicationName,
      dose: '1 g',
      route: o.route,
      frequency: o.frequency,
      underlyingOrder: o,
    );

void main() {
  group('a form never carries the same order twice', () {
    test('a lab request keeps only the tests not yet staged', () {
      final staged = <ClinicalAction>[_lab(['FBC', 'U&E'])];
      final again = stageOrder(staged, _lab(['fbc', 'CRP']));
      expect((again.add as LabActionOrder).tests, ['CRP']);
      expect(again.alreadyStaged, ['fbc']);

      final all = stageOrder(staged, _lab(['FBC']));
      expect(all.add, isNull);
      expect(all.alreadyStaged, ['FBC']);
    });

    test('the same follow-up, procedure or consultation is left out', () {
      final followUp = _order('', ActionCategory.followUp, {'followUpTitle': 'Repeat CT head'});
      final staged = <ClinicalAction>[followUp];
      expect(stageOrder(staged, _order('', ActionCategory.followUp, {'followUpTitle': ' repeat ct head '})).add,
          isNull);
      expect(stageOrder(staged, _order('', ActionCategory.followUp, {'followUpTitle': 'Wound check'})).add,
          isNotNull);
      // The same words in another category are another order.
      expect(stageOrder(staged, _order('', ActionCategory.procedure, {'procedureName': 'Repeat CT head'})).add,
          isNotNull);
    });

    test('an order being edited is not its own duplicate', () {
      final staged = <ClinicalAction>[_lab(['FBC'])];
      expect(stageOrder(staged, _lab(['FBC', 'CRP']), skipIndex: 0).alreadyStaged, isEmpty);
    });

    test('a medicine is started once: the same product, or the same name on the same route', () {
      final staged = <ClinicalAction>[_start(_drug('Ceftriaxone', productId: 'cef-1g'))];
      expect(stageOrder(staged, _start(_drug('Ceftriaxone 2g', productId: 'cef-1g'))).add, isNull);
      expect(stageOrder(staged, _start(_drug('Ceftriaxone', productId: 'cef-2g'))).add, isNotNull,
          reason: 'another product of it is another order');

      final typed = <ClinicalAction>[_start(_drug('Metronidazole'))];
      expect(stageOrder(typed, _start(_drug('metronidazole'))).add, isNull);
      expect(stageOrder(typed, _start(_drug('Metronidazole', route: 'PO'))).add, isNotNull,
          reason: 'IV and PO are two orders');
    });

    test('a second change to a medicine on the chart replaces the first', () {
      final running = _drug('Morphine', id: 'm1');
      final staged = <ClinicalAction>[_lab(['FBC']), _change('hold', running)];
      final stop = stageOrder(staged, _change('stop', running));
      expect(stop.add, isNotNull);
      expect(stop.replaces, 1);
      expect(stageOrder(staged, _change('stop', _drug('Paracetamol', id: 'm2'))).replaces, isNull);
    });
  });

  group('starting a medicine the patient is still on is asked about', () {
    test('when it is active or held', () {
      final chart = <ClinicalAction>[
        _start(_drug('Ceftriaxone', id: 'm1')),
        _start(_drug('Morphine', id: 'm2', status: MedicationOrderStatus.onHold)),
      ];
      final again = duplicateOrders(
          [_start(_drug('Ceftriaxone')), _start(_drug('Morphine')), _start(_drug('Paracetamol'))], chart,
          now: _now);
      expect(again.map((d) => d.existing.id), ['m1', 'm2']);
    });

    test('not when it was stopped, or is given another way', () {
      final chart = <ClinicalAction>[
        _start(_drug('Ceftriaxone', id: 'm1', status: MedicationOrderStatus.discontinued)),
        _start(_drug('Metronidazole', id: 'm2')),
      ];
      expect(
        duplicateOrders([_start(_drug('Ceftriaxone')), _start(_drug('Metronidazole', route: 'PO'))], chart,
            now: _now),
        isEmpty,
      );
    });

    test('a change to a medicine is not a second start of it', () {
      final running = _drug('Morphine', id: 'm1');
      expect(duplicateOrders([_change('stop', running)], [_start(running)], now: _now), isEmpty);
    });
  });
}
