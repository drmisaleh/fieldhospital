// Each injury is a row (20261231600000): it has an id from the moment it is
// marked, a save names the rows it means, and taking off an injury someone
// else recorded - or any once the assessment is signed - asks why.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/body_region.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/trauma/injury_save.dart';

final _t0 = DateTime(2026, 10, 10, 14);

ClinicalService _visit({
  String id = 'e1',
  List<AnatomicalInjury>? injuries,
  DateTime? dischargedAt,
}) => ClinicalService(
  id: id,
  patientId: 'p1',
  type: ServiceType.er,
  timestamp: _t0,
  anatomicalInjuries: injuries,
  dischargeDateTime: dischargedAt,
);

AnatomicalInjury _injury(String id, String finding) => AnatomicalInjury(
  id: id,
  bodyRegion: 'Left thigh',
  regionCode: 'anterior.thigh.left',
  finding: finding,
);

void main() {
  group('An injury', () {
    test('has an id from the moment it is marked', () {
      final region = BodyRegions.coarse.first;
      final a = AnatomicalInjury.at(region, finding: 'Laceration');
      final b = AnatomicalInjury.at(region, finding: 'Laceration');
      expect(a.id, isNotNull);
      expect(a.id, isNot(b.id));
    });

    test('keeps its id through the wire, and withId never replaces one', () {
      final a = _injury('i1', 'GSW');
      final back = AnatomicalInjury.fromMap(a.toMap());
      expect(back.id, 'i1');
      expect(back.withId('other').id, 'i1');
      const legacy = AnatomicalInjury(bodyRegion: 'Chest', finding: 'Burn');
      expect(legacy.toMap().containsKey('id'), isFalse);
      expect(legacy.withId('new').id, 'new');
    });
  });

  group('The mock database (as set_encounter_injuries)', () {
    late MockDatabaseService db;

    setUp(() async {
      Get.reset();
      db = MockDatabaseService();
      await db.addEncounter(_visit());
    });

    Future<List<AnatomicalInjury>> list(String id) async =>
        (await db.getEncounterById(id))?.anatomicalInjuries ?? const [];

    test('records the list it is sent, and its own come off freely', () async {
      await db.setEncounterAnatomicalInjuries('e1', [
        _injury('i1', 'GSW'),
        _injury('i2', 'Shrapnel'),
      ]);
      expect((await list('e1')).map((i) => i.id), ['i1', 'i2']);
      await db.setEncounterAnatomicalInjuries('e1', [_injury('i1', 'GSW')]);
      expect((await list('e1')).map((i) => i.id), ['i1']);
    });

    test('a removed injury stays removed when a stale list names it', () async {
      await db.setEncounterAnatomicalInjuries('e1', [
        _injury('i1', 'GSW'),
        _injury('i2', 'Shrapnel'),
      ]);
      await db.setEncounterAnatomicalInjuries('e1', [_injury('i1', 'GSW')]);
      await db.setEncounterAnatomicalInjuries('e1', [
        _injury('i1', 'GSW'),
        _injury('i2', 'Shrapnel'),
      ]);
      expect((await list('e1')).map((i) => i.id), ['i1']);
    });

    test('an injury nobody here recorded needs a reason to come off', () async {
      await db.addEncounter(
        _visit(id: 'e2', injuries: [_injury('old', 'Burn')]),
      );
      await expectLater(
        db.setEncounterAnatomicalInjuries('e2', const []),
        throwsA(isA<InjuryRemovalNeedsReason>()),
      );
      await db.setEncounterAnatomicalInjuries(
        'e2',
        const [],
        removalReason: 'Wrong patient',
      );
      expect(await list('e2'), isEmpty);
    });

    test('every injury needs its id, and a closed visit takes none', () async {
      await expectLater(
        db.setEncounterAnatomicalInjuries('e1', const [
          AnatomicalInjury(bodyRegion: 'Chest', finding: 'Burn'),
        ]),
        throwsStateError,
      );
      await db.addEncounter(
        _visit(id: 'e3', dischargedAt: _t0.add(const Duration(hours: 3))),
      );
      await expectLater(
        db.setEncounterAnatomicalInjuries('e3', [_injury('i9', 'GSW')]),
        throwsStateError,
      );
    });
  });

  group('Saving from a screen', () {
    late MockDatabaseService db;

    setUp(() async {
      Get.reset();
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
    });
    tearDown(Get.reset);

    Future<void> pumpSaver(
      WidgetTester tester,
      List<AnatomicalInjury> injuries,
      void Function(List<AnatomicalInjury>?) done,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                key: const Key('save'),
                onPressed: () async => done(
                  await saveEncounterInjuries(
                    context,
                    encounterId: 'e2',
                    injuries: injuries,
                  ),
                ),
                child: const Text('Save'),
              ),
            ),
          ),
        ),
      );
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    testWidgets('an injury without an id is given one before it is saved', (
      tester,
    ) async {
      await tester.runAsync(() => db.addEncounter(_visit(id: 'e2')));
      List<AnatomicalInjury>? saved;
      await pumpSaver(tester, const [
        AnatomicalInjury(bodyRegion: 'Chest', finding: 'Burn'),
      ], (s) => saved = s);
      await tester.tap(find.byKey(const Key('save')));
      await settle(tester);
      expect(saved, hasLength(1));
      expect(saved!.single.id, isNotNull);
    });

    testWidgets('taking off an injury someone else recorded asks why', (
      tester,
    ) async {
      await tester.runAsync(
        () => db.addEncounter(
          _visit(id: 'e2', injuries: [_injury('old', 'Burn')]),
        ),
      );
      List<AnatomicalInjury>? saved;
      await pumpSaver(tester, const [], (s) => saved = s);
      await tester.tap(find.byKey(const Key('save')));
      await settle(tester);
      expect(find.byKey(const Key('injury-removal-reason')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('injury-removal-reason')),
        'Recorded in error',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('injury-removal-confirm')));
      await settle(tester);
      expect(saved, isEmpty);
      final visit = (await tester.runAsync(() => db.getEncounterById('e2')))!;
      expect(visit!.anatomicalInjuries, isEmpty);
    });
  });
}
