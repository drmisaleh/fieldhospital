// A patient's recorded sex no longer decides on its own which records their
// chart may hold (20261207200000). These tests defend the three halves of
// that: a patient recorded as other is never kept out and is treated as
// possibly pregnant wherever that is the safer reading; a module limited by
// sex can still reach a chart it does not usually belong to, but only with
// a reason that stays with the chart; and Maternity is never one of those,
// because a pregnancy cannot be recorded for a patient recorded as male.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module_record.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/preset_dose_guard.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/encounter_module_bar.dart';

final _t0 = DateTime(2026, 10, 6);

const _gynaecology = ClinicalModuleRecord(
  key: 'gynaecology',
  name: 'Gynaecology',
  description: 'Gynaecological history, examination and follow-up',
  icon: 'venus',
  color: '#DB2777',
  services: {ServiceType.er, ServiceType.opd, ServiceType.admission},
  genders: {Gender.female},
  sortOrder: 15,
);

Patient _patient(Gender gender, {String id = 'p1'}) => Patient(
      id: id,
      name: 'Test Patient',
      dateOfBirth: DateTime(1995, 1, 1),
      nationalId: 'N-$id',
      gender: gender,
      phoneNumbers: const [],
      createdAt: _t0,
      updatedAt: _t0,
    );

final _gyn = ClinicalModule.fromWire('gynaecology')!;

void main() {
  setUp(() => ClinicalModuleCatalog.load([_gynaecology]));
  tearDown(ClinicalModuleCatalog.reset);

  group('A patient recorded as other', () {
    final other = _patient(Gender.other);

    test('is never kept out by a module limited by sex', () {
      expect(_gyn.definition.availableFor(other), isTrue);
      expect(ClinicalModule.maternity.definition.availableFor(other), isTrue,
          reason: 'a pregnant patient recorded as other needs an antenatal '
              'record like anyone else');
    });

    test('may be pregnant, so every pregnancy check takes the safe branch',
        () {
      expect(other.mayBePregnant, isTrue);
      expect(_patient(Gender.female).mayBePregnant, isTrue);
      expect(_patient(Gender.male).mayBePregnant, isFalse);
    });

    test('is not given a drug avoided in pregnancy as a fixed dose', () {
      String? refusal(Patient p) => adultPresetRefusal(
            patient: p,
            weightKg: 70,
            pregnant: false,
            cautions: const {PresetCaution.notInPregnancy},
            now: _t0,
          );
      expect(refusal(other), isNotNull,
          reason: 'a pregnancy is not excluded without asking');
      expect(refusal(_patient(Gender.male)), isNull);
    });
  });

  group('A patient recorded as male', () {
    final man = _patient(Gender.male);

    test('can be given a module limited to women, with a reason', () {
      expect(_gyn.definition.availableFor(man), isFalse);
      expect(_gyn.definition.allowsReasonFor(man), isTrue);
    });

    test('is never offered Maternity, reason or not', () {
      expect(ClinicalModule.maternity.definition.allowsReasonFor(man), isFalse,
          reason: 'its records need a pregnancy, which cannot be recorded '
              'for him: the recorded sex is corrected first');
    });

    test('a module open to everyone never asks for a reason', () {
      expect(ClinicalModule.trauma.definition.allowsReasonFor(man), isFalse);
    });
  });

  group('The reason', () {
    late MockDatabaseService db;
    late PatientController ctrl;
    final man = _patient(Gender.male);

    Future<ClinicalService> stored(String id) async =>
        (await db.getAllEncountersStream().first).firstWhere((e) => e.id == id);

    setUp(() async {
      Get.reset();
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      await db.addClinicalModule(_gynaecology);
      ctrl = Get.put(PatientController(PatientRepository(db)));
      await Future<void>.delayed(Duration.zero);
    });

    tearDown(Get.reset);

    test('is shown on the chart, though not usually for him', () {
      final chart = ClinicalService(
        id: 'e1',
        patientId: man.id,
        type: ServiceType.opd,
        timestamp: _t0,
        modules: [_gyn],
        moduleReasons: const {'gynaecology': 'Pelvic mass on ultrasound'},
      );
      expect(ctrl.modulesFor(chart, man), [_gyn]);
      expect(
          ctrl.modulesFor(chart.copyWith(moduleReasons: const {}), man),
          isEmpty,
          reason: 'without a reason it is a data error, kept but not shown');
    });

    test('is kept with the module, and goes when the module does', () async {
      final id = await db.addEncounter(ClinicalService(
        id: 'e1',
        patientId: man.id,
        type: ServiceType.opd,
        timestamp: _t0,
        modules: const [],
      ));
      await ctrl.setEncounterModules(await stored(id), [_gyn],
          patient: man, reason: 'Pelvic mass on ultrasound');
      expect((await stored(id)).moduleReasons,
          {'gynaecology': 'Pelvic mass on ultrasound'});

      await ctrl.setEncounterModules(await stored(id), const [],
          patient: man);
      expect((await stored(id)).moduleReasons, isEmpty,
          reason: 'putting it back asks again');
    });
  });

  group('On the module bar', () {
    late MockDatabaseService db;
    final man = _patient(Gender.male);

    setUp(() async {
      Get.reset();
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      // The controller loads the catalogue from the database, over the one
      // set up above.
      await db.addClinicalModule(_gynaecology);
      Get.put(PatientController(PatientRepository(db)));
      await Future<void>.delayed(Duration.zero);
    });

    tearDown(Get.reset);

    Future<void> pumpBar(WidgetTester tester, ClinicalService encounter) =>
        tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: EncounterModuleBar(
              encounter: encounter,
              patient: man,
              canEdit: true,
            ),
          ),
        ));

    testWidgets('asks why before adding a module not usually for him',
        (tester) async {
      final id = await tester.runAsync(() => db.addEncounter(ClinicalService(
            id: 'e1',
            patientId: man.id,
            type: ServiceType.opd,
            timestamp: _t0,
            modules: const [],
          )));
      Future<ClinicalService> stored() async =>
          (await db.getAllEncountersStream().first)
              .firstWhere((e) => e.id == id);
      await pumpBar(tester, (await tester.runAsync(stored))!);

      await tester.tap(find.text('Module'));
      await tester.pumpAndSettle();
      expect(find.text('Not usually for this patient'), findsOneWidget);
      expect(find.text('Maternity'), findsNothing);

      await tester.tap(find.text('Gynaecology'));
      await tester.pumpAndSettle();
      expect(find.text('Add Gynaecology?'), findsOneWidget);
      final confirm = find.byKey(const Key('module-reason-confirm'));
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull,
          reason: 'no reason, no module');

      await tester.enterText(find.byKey(const Key('module-reason-field')),
          'Pelvic mass on ultrasound');
      await tester.pump();
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      final after = (await tester.runAsync(stored))!;
      expect(after.modules, [_gyn]);
      expect(after.moduleReasons['gynaecology'], 'Pelvic mass on ultrasound');
    });

    testWidgets("the module's menu shows the reason", (tester) async {
      await pumpBar(
        tester,
        ClinicalService(
          id: 'e1',
          patientId: man.id,
          type: ServiceType.opd,
          timestamp: _t0,
          modules: [_gyn],
          moduleSources: const {'gynaecology': ModuleSource.manual},
          moduleReasons: const {'gynaecology': 'Pelvic mass on ultrasound'},
        ),
      );
      await tester.tap(find.text('Gynaecology'));
      await tester.pumpAndSettle();
      expect(find.text('Added on this chart: Pelvic mass on ultrasound'),
          findsOneWidget);
    });
  });
}
