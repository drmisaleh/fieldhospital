// Which modules exist is a catalogue (20261125200000): rows an administrator
// edits, laid over what the code knows about the eight built-in pages. These
// tests defend what that layering must get right - a row renames and rescopes
// a module but never widens Maternity, a module somebody added gets a page
// and an address of its own, and a module nobody here can describe (switched
// off, or from a newer build) is hidden without ever being lost.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/checkpoint_form.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module_record.dart';
import 'package:icrc_fieldhospital/data/models/clinical_note_type.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_template.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/clinical_plan_templates.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

final _t0 = DateTime(2026, 10, 6);

Patient _patient(Gender gender) => Patient(
      id: 'p1',
      name: 'Test Patient',
      dateOfBirth: DateTime(1990, 1, 1),
      nationalId: 'N-p1',
      gender: gender,
      phoneNumbers: const [],
      createdAt: _t0,
      updatedAt: _t0,
    );

const _woundCare = ClinicalModuleRecord(
  key: 'wound_care',
  name: 'Wound care',
  description: 'Dressings, drains and debridement',
  icon: 'bandage',
  color: '#0D9488',
  services: {ServiceType.opd, ServiceType.admission},
  sortOrder: 15,
);

void main() {
  tearDown(ClinicalModuleCatalog.reset);

  group('Before the catalogue loads', () {
    setUp(ClinicalModuleCatalog.reset);

    test('the eight built-in modules describe themselves from code', () {
      expect(ClinicalModule.values, ClinicalModule.builtIns);
      final def = ClinicalModule.physiotherapy.definition;
      expect(def.displayName, 'Physiotherapy');
      expect(def.isOffered, isTrue);
      expect(def.supportsService(ServiceType.er), isFalse);
      expect(def.tab, EncounterTab.physiotherapy);
    });

    test('a key nobody describes is kept but never offered', () {
      final m = ClinicalModule.fromWire('wound_care')!;
      expect(m.wire, 'wound_care');
      expect(m.definition.isKnown, isFalse);
      expect(m.definition.isOffered, isFalse);
      expect(ClinicalModule.values, isNot(contains(m)));
    });
  });

  group('A row over a built-in module', () {
    test('renames and rescopes it', () {
      ClinicalModuleCatalog.load([
        const ClinicalModuleRecord(
          key: 'physiotherapy',
          name: 'Rehabilitation',
          services: {ServiceType.er, ServiceType.opd, ServiceType.admission},
          isBuiltIn: true,
          sortOrder: 70,
        ),
      ]);
      final def = ClinicalModule.physiotherapy.definition;
      expect(def.displayName, 'Rehabilitation');
      expect(def.supportsService(ServiceType.er), isTrue);
      // The page is still code's.
      expect(def.page, ModulePage.physiotherapy);
      expect(def.pathway, ClinicalPathwayKind.physiotherapy);
    });

    test('switches it off', () {
      ClinicalModuleCatalog.load([
        const ClinicalModuleRecord(
          key: 'burns',
          name: 'Burns',
          isBuiltIn: true,
          isActive: false,
        ),
      ]);
      expect(ClinicalModule.burns.definition.isOffered, isFalse);
      expect(ClinicalModule.values, contains(ClinicalModule.burns),
          reason: 'still listed, so it can be switched back on');
    });

    test('never widens Maternity past women', () {
      ClinicalModuleCatalog.load([
        const ClinicalModuleRecord(
          key: 'maternity',
          name: 'Maternity',
          genders: {Gender.female, Gender.male},
          isBuiltIn: true,
        ),
      ]);
      final def = ClinicalModule.maternity.definition;
      expect(def.genders, {Gender.female});
      expect(def.availableFor(_patient(Gender.male)), isFalse);
    });

    test('puts the modules in its own order', () {
      ClinicalModuleCatalog.load([
        const ClinicalModuleRecord(
            key: 'mhpss', name: 'MHPSS', isBuiltIn: true, sortOrder: 1),
      ]);
      expect(ClinicalModule.values.first, ClinicalModule.mhpss);
    });
  });

  group('A module an administrator added', () {
    setUp(() => ClinicalModuleCatalog.load([_woundCare]));

    test('is composed, and offered', () {
      final def = ClinicalModule.fromWire('wound_care')!.definition;
      expect(def.isComposed, isTrue);
      expect(def.isOffered, isTrue);
      expect(def.displayName, 'Wound care');
      expect(def.iconKey, 'bandage');
      expect(def.supportsService(ServiceType.er), isFalse);
    });

    test('takes its place among the built-ins', () {
      final keys = ClinicalModule.values.map((m) => m.wire).toList();
      expect(keys.indexOf('wound_care'), keys.indexOf('maternity') + 1,
          reason: 'sort order 15 falls between maternity (10) and stoma (20)');
    });

    test('is addressed on the chart by its key', () {
      final m = ClinicalModule.fromWire('wound_care')!;
      expect(m.definition.tab, isNull);
      expect(m.definition.tabSlug, 'wound_care');
      expect(ClinicalModuleDefinition.moduleOfSlug('wound_care'), m);
    });

    test('a built-in is addressed by its tab, never its key', () {
      expect(ClinicalModuleDefinition.moduleOfSlug('physio'),
          ClinicalModule.physiotherapy);
      expect(ClinicalModuleDefinition.moduleOfSlug('physiotherapy'), isNull);
      expect(ClinicalModuleDefinition.moduleOfSlug('notes'), isNull);
    });

    test('a row that claims a built-in page this build lacks is not shown',
        () {
      ClinicalModuleCatalog.load([
        const ClinicalModuleRecord(
            key: 'ophthalmology', name: 'Ophthalmology', isBuiltIn: true),
      ]);
      final def = ClinicalModule.fromWire('ophthalmology')!.definition;
      expect(def.isKnown, isFalse,
          reason: 'a newer build has its page; this one would show nothing');
    });
  });

  group('A catalogue row', () {
    test('survives a round trip', () {
      final back = ClinicalModuleRecord.fromMap(_woundCare.toMap());
      expect(back.key, 'wound_care');
      expect(back.services, {ServiceType.opd, ServiceType.admission});
      expect(back.icon, 'bandage');
      expect(back.sortOrder, 15);
    });

    test('reads the snake_case row the database sends', () {
      final row = ClinicalModuleRecord.fromMap({
        'key': 'maternity',
        'name': 'Maternity',
        'services': ['er', 'admission'],
        'genders': ['female'],
        'is_built_in': true,
        'is_active': false,
        'sort_order': 10,
      });
      expect(row.isBuiltIn, isTrue);
      expect(row.isActive, isFalse);
      expect(row.genders, {Gender.female});
      expect(row.services, {ServiceType.er, ServiceType.admission});
    });

    test("the enum's old names still read as their keys", () {
      expect(ClinicalModule.fromWire('stomaClosure'),
          same(ClinicalModule.stomaClosure));
      expect(ClinicalModule.fromWire('stump_revision'),
          same(ClinicalModule.stumpRevision));
    });
  });

  group('What a module is made of', () {
    final wound = ClinicalModule.fromWire('wound_care')!;
    // Order sets follow only modules something here describes.
    setUp(() => ClinicalModuleCatalog.load([_woundCare]));

    test('a checkpoint form keeps its module through the row', () {
      final form = CheckpointForm(
        id: 'f1',
        code: 'wound_check',
        name: 'Wound check',
        clinicalModule: wound,
      );
      expect(form.toMap()['clinicalModule'], 'wound_care');
      expect(CheckpointForm.fromMap(form.toMap()).clinicalModule, wound);
      expect(
        CheckpointForm.fromMap({...form.toMap(), 'clinicalModule': null})
            .clinicalModule,
        isNull,
      );
      expect(form.copyWith(clearClinicalModule: true).toMap()['clinicalModule'],
          isNull,
          reason: 'taking the tag off must reach the column');
    });

    test('a note type keeps its module through the row', () {
      final type = ClinicalNoteTypeDefinition(
        code: 'woundReview',
        name: 'Wound review',
        clinicalModule: wound,
      );
      expect(ClinicalNoteTypeDefinition.fromMap(type.toMap()).clinicalModule,
          wound);
      expect(
        ClinicalNoteTypeDefinition.fromMap({
          ...type.toMap(),
          'clinicalModule': null,
          'clinical_module': 'wound_care',
        }).clinicalModule,
        wound,
        reason: 'the snake_case column reads too',
      );
    });

    test("a saved order set tagged with a module joins that module's sets",
        () {
      OrderSetTemplate saved(String title, ClinicalModule? module) =>
          OrderSetTemplate.fromPlanTemplate(ClinicalPlanTemplate(
            id: title,
            title: title,
            clinicalModule: module,
            createdAt: _t0,
            updatedAt: _t0,
          ));
      final sets = ClinicalPlanTemplates.getModuleOrderSets(
        [ClinicalModule.stomaClosure, wound],
        saved: [
          saved('Stoma teaching', ClinicalModule.stomaClosure),
          saved('Daily dressing', wound),
          saved('Sepsis bundle', null),
        ],
      );
      // In the catalogue's order: wound care's row has order 0.
      expect(sets.map((s) => s.title), [
        'Daily dressing',
        'Distal Contrast Loopogram Workup',
        'Stoma teaching',
      ]);
      expect(sets[1].module, ClinicalModule.stomaClosure,
          reason: 'a built-in set carries its module too, for grouping');
    });
  });

  group('On a chart', () {
    late MockDatabaseService db;
    late PatientController ctrl;

    setUp(() async {
      Get.reset();
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      ctrl = Get.put(PatientController(PatientRepository(db)));
      await Future<void>.delayed(Duration.zero);
    });

    tearDown(Get.reset);

    ClinicalService encounter({List<ClinicalModule>? modules}) =>
        ClinicalService(
          id: 'e1',
          patientId: 'p1',
          type: ServiceType.admission,
          timestamp: _t0,
          modules: modules,
        );

    test('a module added through the controller is offered at once', () async {
      expect(await ctrl.saveClinicalModule(_woundCare, isNew: true), isTrue);
      final m = ClinicalModule.fromWire('wound_care')!;
      expect(m.definition.isOffered, isTrue);
      expect(
        ctrl.modulesFor(encounter(modules: [m]), _patient(Gender.male)),
        [m],
      );
    });

    test('a switched-off module is hidden from the chart', () async {
      await ctrl.saveClinicalModule(_woundCare, isNew: true);
      await ctrl.setClinicalModuleActive(_woundCare, false);
      final m = ClinicalModule.fromWire('wound_care')!;
      expect(
        ctrl.modulesFor(
            encounter(modules: [m, ClinicalModule.trauma]),
            _patient(Gender.male)),
        [ClinicalModule.trauma],
      );
    });

    test('taking a visible module off keeps the hidden ones', () async {
      await ctrl.saveClinicalModule(_woundCare, isNew: true);
      await ctrl.setClinicalModuleActive(_woundCare, false);
      final m = ClinicalModule.fromWire('wound_care')!;
      final id = await db.addEncounter(
          encounter(modules: [ClinicalModule.trauma, m]));
      final stored = (await db.getAllEncountersStream().first)
          .firstWhere((e) => e.id == id);

      // What the module bar does: the visible set, minus the one removed.
      await ctrl.setEncounterModules(stored, const []);

      final after = (await db.getAllEncountersStream().first)
          .firstWhere((e) => e.id == id);
      expect(after.modules, [m],
          reason: 'nobody could see wound care to decide to remove it');
    });

    test('a built-in row cannot be added from the app', () async {
      expect(
        await ctrl.saveClinicalModule(
          const ClinicalModuleRecord(
              key: 'ophthalmology', name: 'Eyes', isBuiltIn: true),
          isNew: true,
        ),
        isFalse,
      );
    });
  });
}
