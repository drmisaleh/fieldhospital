// A service line used to say one thing about what its charts show:
// uses_maternity_records. Clinical modules (20260916200000) make that a set,
// and let a chart carry a set of its own that overrides the line - which is
// how a module is attached to one visit without moving the patient's team.
//
// These tests defend the things that are easy to get wrong: that a row
// written before the migration still reads, that an empty set is a decision
// rather than an absence, and - since a chart keeps the modules it was opened
// with (20261205200000) - that a change to its line is offered, never
// imposed, and that a module taken off stays off.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/fracture.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/pregnancy.dart';
import 'package:icrc_fieldhospital/data/models/service_line.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/clinical_plan_templates.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

final _created = DateTime(2026, 9, 16);

Patient _patient(
  Gender gender, {
  int ageYears = 30,
  String id = 'p1',
}) {
  return Patient(
    id: id,
    name: 'Test Patient',
    dateOfBirth: DateTime(_created.year - ageYears, 1, 1),
    nationalId: 'N-$id',
    gender: gender,
    phoneNumbers: const [],
    createdAt: _created,
    updatedAt: _created,
  );
}

ServiceLine _line(
  String id,
  String name, {
  List<ClinicalModule> capabilities = const [],
  List<Gender> genders = const [],
  int? minAge,
  int? maxAge,
}) =>
    ServiceLine(
      id: id,
      name: name,
      code: name.substring(0, 3).toUpperCase(),
      capabilities: capabilities,
      eligibleGenders: genders,
      minAge: minAge,
      maxAge: maxAge,
      createdAt: _created,
    );

ClinicalService _encounter({
  String id = 'e1',
  String patientId = 'p1',
  String? serviceLineId,
  List<ClinicalModule>? modules,
}) =>
    ClinicalService(
      id: id,
      patientId: patientId,
      type: ServiceType.admission,
      timestamp: _created,
      serviceLineId: serviceLineId,
      modules: modules,
    );

/// Seeds the mock and lets the controller's stream binding deliver it.
///
/// PatientController binds every list in onInit, and the mock's stream yields
/// its (empty) contents straight away - so assigning to ctrl.serviceLines
/// directly is clobbered a microtask later. Seed the database instead.
Future<void> _seedLines(
    MockDatabaseService db, List<ServiceLine> lines) async {
  for (final line in lines) {
    await db.addServiceLine(line);
  }
  await Future<void>.delayed(Duration.zero);
}

void main() {
  group("A service line's capabilities", () {
    test('a line carrying the maternity module still reports the old flag', () {
      final line = _line('sl1', 'Maternity',
          capabilities: const [ClinicalModule.maternity]);
      expect(line.usesMaternityRecords, isTrue);
      expect(line.hasCapability(ClinicalModule.maternity), isTrue);
    });

    test('a line carrying no modules reports the old flag false', () {
      expect(_line('sl2', 'General').usesMaternityRecords, isFalse);
    });

    test('a line row written before modules keeps its maternity records', () {
      final legacy = ServiceLine.fromMap({
        'id': 'sl1',
        'name': 'Maternity',
        'code': 'MAT',
        'uses_maternity_records': true,
        'createdAt': _created.toIso8601String(),
      });
      expect(legacy.capabilities, [ClinicalModule.maternity]);
      expect(legacy.usesMaternityRecords, isTrue);
    });

    test('a module this build has never heard of is kept, and not shown', () {
      // Kept so that saving the line here does not take it off; not shown,
      // because nothing here can say what it is.
      final future = ServiceLine.fromMap({
        'id': 'sl1',
        'name': 'Future',
        'code': 'FUT',
        'capabilities': ['maternity', 'orthopaedics_2027'],
        'createdAt': _created.toIso8601String(),
      });
      expect(future.capabilities.map((m) => m.wire),
          ['maternity', 'orthopaedics_2027']);
      expect(ServiceLine.fromMap(future.toMap()).capabilities,
          future.capabilities,
          reason: 'a round trip through the row must not lose it');
      expect(future.capabilitySummary, 'Maternity');
      expect(ClinicalModule.fromWire('orthopaedics_2027')!.definition.isOffered,
          isFalse);
    });

    test('a value that is not a module key at all is dropped', () {
      final odd = ServiceLine.fromMap({
        'id': 'sl1',
        'name': 'Odd',
        'code': 'ODD',
        'capabilities': ['maternity', 'Not A Key!', ''],
        'createdAt': _created.toIso8601String(),
      });
      expect(odd.capabilities, [ClinicalModule.maternity]);
    });

    test('capabilities survive a round trip through the row', () {
      final line = _line('sl1', 'Mixed', capabilities: const [
        ClinicalModule.stumpRevision,
        ClinicalModule.maternity,
      ]);
      final restored = ServiceLine.fromMap(line.toMap());
      // Enum order, so two equal sets always compare the same way.
      expect(restored.capabilities,
          [ClinicalModule.maternity, ClinicalModule.stumpRevision]);
      expect(restored.capabilitySummary, 'Maternity • Stump Revision');
    });
  });

  group("A chart's own module set", () {
    test('an absent key is no choice at all; an empty array is a choice', () {
      expect(ClinicalService.fromMap(_encounter().toMap()).modules, isNull);
      final emptied = ClinicalService.fromMap({
        ..._encounter().toMap(),
        'modules': <String>[],
      });
      expect(emptied.modules, isNotNull);
      expect(emptied.modules, isEmpty);
    });

    test('a module set survives a round trip through the row', () {
      final enc = _encounter(modules: const [ClinicalModule.stomaClosure]);
      expect(ClinicalService.fromMap(enc.toMap()).modules,
          [ClinicalModule.stomaClosure]);
    });

    test('clearModules puts the chart back to having made no choice', () {
      final enc = _encounter(modules: const [ClinicalModule.maternity]);
      expect(enc.copyWith(clearModules: true).modules, isNull);
    });
  });

  group('Which modules a chart shows', () {
    late MockDatabaseService db;
    late PatientController ctrl;

    setUp(() async {
      Get.reset();
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      ctrl = Get.put(PatientController(PatientRepository(db)));
      await _seedLines(db, [
        _line('sl-mat', 'Maternity',
            capabilities: const [ClinicalModule.maternity],
            genders: const [Gender.female],
            minAge: 12,
            maxAge: 55),
        _line('sl-gen', 'General'),
      ]);
    });

    tearDown(Get.reset);

    test('a chart with no set of its own follows its service line', () {
      final woman = _patient(Gender.female);
      expect(
        ctrl.modulesFor(_encounter(serviceLineId: 'sl-mat'), woman),
        [ClinicalModule.maternity],
      );
    });

    test('a chart on no line and with no set shows nothing specialised', () {
      expect(ctrl.modulesFor(_encounter(), _patient(Gender.male)), isEmpty);
    });

    test('a pregnancy on file brings the maternity records without a line', () {
      final woman = _patient(Gender.female);
      ctrl.currentPregnancies.assignAll([
        Pregnancy(
            id: 'pg1',
            patientId: woman.id,
            status: PregnancyStatus.active,
            createdAt: _created),
      ]);
      expect(ctrl.modulesFor(_encounter(), woman), [ClinicalModule.maternity]);
    });

    test('a chart may drop a module without leaving the team', () {
      final woman = _patient(Gender.female);
      final detached =
          _encounter(serviceLineId: 'sl-mat', modules: const []);
      expect(ctrl.modulesFor(detached, woman), isEmpty,
          reason: 'the clinician put the partograph away');
      expect(detached.serviceLineId, 'sl-mat',
          reason: 'she is still a Maternity patient, and still in its census');
    });

    test('a decision outranks a pregnancy on file', () {
      final woman = _patient(Gender.female);
      ctrl.currentPregnancies.assignAll([
        Pregnancy(
            id: 'pg1',
            patientId: woman.id,
            status: PregnancyStatus.active,
            createdAt: _created),
      ]);
      expect(ctrl.modulesFor(_encounter(modules: const []), woman), isEmpty,
          reason: 'detaching must actually detach, or it is not a control');
    });

    test('a general patient may be given a module their line never had', () {
      final man = _patient(Gender.male);
      expect(
        ctrl.modulesFor(
            _encounter(modules: const [ClinicalModule.stomaClosure]), man),
        [ClinicalModule.stomaClosure],
      );
    });

    test('a man never shows the maternity records, however he got them', () {
      expect(
        ctrl.modulesFor(
            _encounter(modules: const [ClinicalModule.maternity]),
            _patient(Gender.male)),
        isEmpty,
      );
    });
  });

  group('Offering a module', () {
    late MockDatabaseService db;
    late PatientController ctrl;

    setUp(() async {
      Get.reset();
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      ctrl = Get.put(PatientController(PatientRepository(db)));
      await _seedLines(db, [
        _line('sl-mat', 'Maternity',
            capabilities: const [ClinicalModule.maternity],
            genders: const [Gender.female],
            minAge: 12,
            maxAge: 55),
      ]);
    });

    tearDown(Get.reset);

    test('a woman of childbearing age on no line is offered maternity', () {
      expect(
        ctrl.suggestedModulesFor(_encounter(), _patient(Gender.female)),
        contains(ClinicalModule.maternity),
      );
    });

    test('a man is never offered maternity', () {
      expect(
        ctrl.suggestedModulesFor(_encounter(), _patient(Gender.male)),
        isNot(contains(ClinicalModule.maternity)),
      );
    });

    test('a girl below the line\'s age window is not offered it', () {
      expect(
        ctrl.suggestedModulesFor(
            _encounter(), _patient(Gender.female, ageYears: 6)),
        isEmpty,
        reason: 'the window is a row on the line, not a number in the code',
      );
    });

    test('a module taken off the chart is not offered back', () {
      final woman = _patient(Gender.female);
      expect(ctrl.suggestedModulesFor(_encounter(modules: const []), woman),
          contains(ClinicalModule.maternity),
          reason: 'a chart with a set of its own is still told what fits');
      expect(
        ctrl.suggestedModulesFor(
          _encounter(modules: const []).copyWith(
              moduleSources: const {'maternity': ModuleSource.removed}),
          woman,
        ),
        isEmpty,
        reason: 'but a clinician who took it off has decided',
      );
    });

    test('a suggestion waved away does not come back', () {
      final woman = _patient(Gender.female);
      expect(ctrl.suggestedModulesFor(_encounter(), woman), isNotEmpty);
      ctrl.dismissModuleSuggestion('e1', ClinicalModule.maternity);
      expect(ctrl.suggestedModulesFor(_encounter(), woman), isEmpty);
    });

    test('waving one chart\'s suggestion away leaves another chart alone', () {
      final woman = _patient(Gender.female);
      ctrl.dismissModuleSuggestion('e1', ClinicalModule.maternity);
      expect(ctrl.suggestedModulesFor(_encounter(id: 'e2'), woman), isNotEmpty);
    });

    test('a module already in force is not also offered', () {
      expect(
        ctrl.suggestedModulesFor(
            _encounter(serviceLineId: 'sl-mat'), _patient(Gender.female)),
        isEmpty,
      );
    });
  });

  group('Offering what a line no longer brings to every chart', () {
    // 20261206200000: Orthopaedics stopped bringing Physiotherapy, and General
    // Surgery Trauma. Each is offered instead when the record says why.
    late MockDatabaseService db;
    late PatientController ctrl;
    final man = _patient(Gender.male);

    setUp(() async {
      Get.reset();
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      ctrl = Get.put(PatientController(PatientRepository(db)));
      await Future<void>.delayed(Duration.zero);
    });

    tearDown(Get.reset);

    test('a fracture being treated offers physiotherapy', () async {
      final chart = _encounter(modules: const [ClinicalModule.orthopaedics]);
      expect(ctrl.suggestedModulesFor(chart, man),
          isNot(contains(ClinicalModule.physiotherapy)));

      await db.addFracture(Fracture(
        id: '',
        patientId: man.id,
        bone: FractureBone.tibia,
        side: FractureSide.left,
        status: FractureStatus.healing,
        injuredOn: _created,
        createdAt: _created,
      ));
      await Future<void>.delayed(Duration.zero);
      expect(ctrl.suggestedModulesFor(chart, man),
          contains(ClinicalModule.physiotherapy));
    });

    test('injuries mapped in the ER offer trauma on the admission', () async {
      const injury = AnatomicalInjury(
          bodyRegion: 'Left thigh', finding: 'Fragment wound');
      await db.addEncounter(ClinicalService(
        id: 'er1',
        patientId: man.id,
        type: ServiceType.er,
        timestamp: _created,
        dischargeDateTime: _created,
        modules: const [ClinicalModule.trauma],
        anatomicalInjuries: const [injury],
      ));
      await Future<void>.delayed(Duration.zero);

      final admission = ClinicalService(
        id: 'adm1',
        patientId: man.id,
        type: ServiceType.admission,
        timestamp: _created,
        parentEncounterId: 'er1',
        modules: const [],
      );
      expect(ctrl.suggestedModulesFor(admission, man),
          contains(ClinicalModule.trauma),
          reason: 'the ER visit is closed, but its injuries came with him');

      final elective = admission.copyWith(id: 'adm2', parentEncounterId: 'x');
      expect(ctrl.suggestedModulesFor(elective, man),
          isNot(contains(ClinicalModule.trauma)),
          reason: 'a hernia repair does not need an injury score');
    });
  });

  group('A chart keeps its modules', () {
    late MockDatabaseService db;
    late PatientController ctrl;
    final man = _patient(Gender.male);

    ClinicalService frozen(String line, List<ClinicalModule> modules,
            [Map<String, ModuleSource>? sources]) =>
        _encounter(serviceLineId: line, modules: modules).copyWith(
            moduleSources: sources ??
                {for (final m in modules) m.wire: ModuleSource.line});

    Future<ClinicalService> stored(String id) async =>
        (await db.getAllEncountersStream().first).firstWhere((e) => e.id == id);

    setUp(() async {
      Get.reset();
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      ctrl = Get.put(PatientController(PatientRepository(db)));
      await _seedLines(db, [
        _line('sl-ortho', 'Orthopaedics', capabilities: const [
          ClinicalModule.trauma,
          ClinicalModule.physiotherapy,
        ]),
        _line('sl-surg', 'General Surgery',
            capabilities: const [ClinicalModule.burns]),
      ]);
    });

    tearDown(Get.reset);

    test('a change to the line does not reach a chart already open', () async {
      final chart = frozen('sl-ortho', const [ClinicalModule.trauma]);
      expect(ctrl.modulesFor(chart, man), [ClinicalModule.trauma],
          reason: 'the line now also carries Physiotherapy, but this chart '
              'was opened before it did');
      final update = ctrl.lineModuleUpdate(chart, man);
      expect(update.adds, [ClinicalModule.physiotherapy]);
      expect(update.drops, isEmpty);
    });

    test('a chart that matches its line is offered nothing', () {
      final chart = frozen('sl-ortho',
          const [ClinicalModule.trauma, ClinicalModule.physiotherapy]);
      final update = ctrl.lineModuleUpdate(chart, man);
      expect(update.adds, isEmpty);
      expect(update.drops, isEmpty);
    });

    test('a transfer offers the new line, and keeps what was added by hand',
        () {
      final chart = frozen(
        'sl-surg',
        const [ClinicalModule.trauma, ClinicalModule.mhpss],
        const {'trauma': ModuleSource.line, 'mhpss': ModuleSource.manual},
      );
      final update = ctrl.lineModuleUpdate(chart, man);
      expect(update.adds, [ClinicalModule.burns]);
      expect(update.drops, [ClinicalModule.trauma],
          reason: 'Trauma came from the old line; MHPSS was a clinician\'s '
              'decision and is never taken away by a line');
    });

    test('a module taken off is not offered back by the line', () {
      final chart = frozen(
        'sl-ortho',
        const [ClinicalModule.trauma],
        const {
          'trauma': ModuleSource.line,
          'physiotherapy': ModuleSource.removed,
        },
      );
      expect(ctrl.lineModuleUpdate(chart, man).adds, isEmpty);
    });

    test('applying the line records where each module came from', () async {
      final id = await db.addEncounter(frozen(
        'sl-surg',
        const [ClinicalModule.trauma, ClinicalModule.mhpss],
        const {'trauma': ModuleSource.line, 'mhpss': ModuleSource.manual},
      ));
      await ctrl.applyLineModules(await stored(id), man);

      final after = await stored(id);
      expect(after.modules,
          unorderedEquals(const [ClinicalModule.mhpss, ClinicalModule.burns]));
      expect(after.moduleSources, {
        'mhpss': ModuleSource.manual,
        'burns': ModuleSource.line,
        'trauma': ModuleSource.removed,
      });
    });

    test('taking one off is recorded, and an empty set is stored', () async {
      final id = await db
          .addEncounter(frozen('sl-ortho', const [ClinicalModule.trauma]));
      await ctrl.setEncounterModules(await stored(id), const [],
          patient: man);

      final after = await stored(id);
      expect(after.modules, isEmpty,
          reason: 'an empty set is a decision and must be stored');
      expect(after.moduleSources, {'trauma': ModuleSource.removed});
    });

    test('an accepted suggestion says so', () async {
      final id = await db
          .addEncounter(frozen('sl-ortho', const [ClinicalModule.trauma]));
      await ctrl.setEncounterModules(
        await stored(id),
        const [ClinicalModule.trauma, ClinicalModule.mhpss],
        source: ModuleSource.suggested,
        patient: man,
      );

      final after = await stored(id);
      expect(ctrl.moduleSourceOf(after, ClinicalModule.trauma),
          ModuleSource.line);
      expect(ctrl.moduleSourceOf(after, ClinicalModule.mhpss),
          ModuleSource.suggested);
    });

    test('a module the line brought but this visit does not show is kept',
        () async {
      // Trauma is not outpatient work: an OPD chart on Orthopaedics holds it
      // without showing it. Adding a module from what is shown must not
      // quietly record it as taken off.
      final id = await db.addEncounter(
          frozen('sl-ortho', const [ClinicalModule.trauma])
              .copyWith(type: ServiceType.opd));
      final chart = await stored(id);
      expect(ctrl.modulesFor(chart, man), isEmpty);

      await ctrl.setEncounterModules(chart, const [ClinicalModule.mhpss],
          patient: man);
      final after = await stored(id);
      expect(after.modules,
          unorderedEquals(const [ClinicalModule.mhpss, ClinicalModule.trauma]));
      expect(after.moduleSources['trauma'], ModuleSource.line);
    });

    test('a whole-row update leaves the modules alone', () async {
      final id = await db
          .addEncounter(frozen('sl-ortho', const [ClinicalModule.trauma]));
      final stale = await stored(id);
      await ctrl.setEncounterModules(
          stale, const [ClinicalModule.trauma, ClinicalModule.mhpss],
          patient: man);

      await db.patchEncounter(id, stale.copyWith(bedNumber: '4').toMap());
      expect((await stored(id)).modules,
          unorderedEquals(const [ClinicalModule.trauma, ClinicalModule.mhpss]),
          reason: 'a stale copy of the row must not undo a module somebody '
              'else just added');
    });
  });

  group('Order sets a module brings', () {
    test('a chart with no modules is offered none of them', () {
      expect(ClinicalPlanTemplates.getModuleOrderSets(const []), isEmpty);
    });

    test('the maternity module brings the labour bundle', () {
      final sets =
          ClinicalPlanTemplates.getModuleOrderSets([ClinicalModule.maternity]);
      expect(sets.map((s) => s.title), ['Active Labour Admission Bundle']);
    });

    test('the stoma module brings the loopogram workup', () {
      final sets = ClinicalPlanTemplates.getModuleOrderSets(
          [ClinicalModule.stomaClosure]);
      expect(sets.map((s) => s.title), ['Distal Contrast Loopogram Workup']);
    });

    test('a module set never joins the diagnosis fallback pool', () {
      // getSuggestedOrderSets returns everything when nothing matches, so a
      // labour bundle reaching that list would be offered to a man with a
      // fracture.
      final fallback = ClinicalPlanTemplates.getSuggestedOrderSets(const []);
      expect(fallback.map((s) => s.title),
          isNot(contains('Active Labour Admission Bundle')));
      expect(fallback.map((s) => s.title),
          isNot(contains('Stump Wrapping & Desensitization Protocol')));
    });

    test('two modules bring both, in module order', () {
      final sets = ClinicalPlanTemplates.getModuleOrderSets(
          [ClinicalModule.stumpRevision, ClinicalModule.maternity]);
      expect(sets.map((s) => s.title), [
        'Active Labour Admission Bundle',
        'Stump Wrapping & Desensitization Protocol',
      ]);
    });

    test('a bundle builds real orders, stamped at apply time', () {
      final before = DateTime.now();
      final built = ClinicalPlanTemplates.getModuleOrderSets(
              [ClinicalModule.maternity])
          .single
          .actionBuilder(
            patientId: 'p1',
            encounterId: 'e1',
            planId: 'pl1',
            clinicianName: 'Dr Test',
          );
      expect(built, isNotEmpty);
      expect(built.every((a) => a.patientId == 'p1'), isTrue);
      expect(
        built.every((a) => !a.createdAt.isBefore(before)),
        isTrue,
        reason: 'the catalogue-build clock would backdate every order',
      );
    });
  });

  group('Care service scoping of clinical modules (ER, OPD, Inpatient)', () {
    late MockDatabaseService db;
    late PatientController ctrl;

    setUp(() async {
      Get.reset();
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      ctrl = Get.put(PatientController(PatientRepository(db)));
      await _seedLines(db, [
        _line('sl-mixed', 'Multi-Specialty',
            capabilities: const [
              ClinicalModule.trauma,
              ClinicalModule.burns,
              ClinicalModule.stomaClosure,
              ClinicalModule.stumpRevision,
              ClinicalModule.maternity,
            ]),
      ]);
    });

    tearDown(Get.reset);

    test('ClinicalModuleDefinition supportsService matches clinical policy', () {
      expect(ClinicalModule.trauma.supportsService(ServiceType.er), isTrue);
      expect(ClinicalModule.trauma.supportsService(ServiceType.admission), isTrue);
      expect(ClinicalModule.trauma.supportsService(ServiceType.opd), isFalse);

      expect(ClinicalModule.burns.supportsService(ServiceType.er), isTrue);
      expect(ClinicalModule.burns.supportsService(ServiceType.admission), isTrue);
      expect(ClinicalModule.burns.supportsService(ServiceType.opd), isFalse);

      expect(ClinicalModule.stomaClosure.supportsService(ServiceType.opd), isTrue);
      expect(ClinicalModule.stomaClosure.supportsService(ServiceType.admission), isTrue);
      expect(ClinicalModule.stomaClosure.supportsService(ServiceType.er), isFalse);

      expect(ClinicalModule.stumpRevision.supportsService(ServiceType.opd), isTrue);
      expect(ClinicalModule.stumpRevision.supportsService(ServiceType.admission), isTrue);
      expect(ClinicalModule.stumpRevision.supportsService(ServiceType.er), isFalse);

      expect(ClinicalModule.maternity.supportsService(ServiceType.er), isTrue);
      expect(ClinicalModule.maternity.supportsService(ServiceType.opd), isTrue);
      expect(ClinicalModule.maternity.supportsService(ServiceType.admission), isTrue);

      expect(ClinicalModule.pediatrics.supportsService(ServiceType.er), isTrue);
      expect(ClinicalModule.pediatrics.supportsService(ServiceType.opd), isTrue);
      expect(ClinicalModule.pediatrics.supportsService(ServiceType.admission), isTrue);
    });

    test('an ER encounter filters out stoma and stump revision even if on service line', () {
      final woman = _patient(Gender.female);
      final erEnc = ClinicalService(
        id: 'e-er',
        patientId: woman.id,
        type: ServiceType.er,
        timestamp: _created,
        serviceLineId: 'sl-mixed',
      );

      final modules = ctrl.modulesFor(erEnc, woman);
      expect(modules, contains(ClinicalModule.maternity));
      expect(modules, contains(ClinicalModule.burns));
      expect(modules, contains(ClinicalModule.trauma));
      expect(modules, isNot(contains(ClinicalModule.stomaClosure)));
      expect(modules, isNot(contains(ClinicalModule.stumpRevision)));
    });

    test('an OPD encounter filters out trauma and burns even if on service line', () {
      final woman = _patient(Gender.female);
      final opdEnc = ClinicalService(
        id: 'e-opd',
        patientId: woman.id,
        type: ServiceType.opd,
        timestamp: _created,
        serviceLineId: 'sl-mixed',
      );

      final modules = ctrl.modulesFor(opdEnc, woman);
      expect(modules, contains(ClinicalModule.maternity));
      expect(modules, contains(ClinicalModule.stomaClosure));
      expect(modules, contains(ClinicalModule.stumpRevision));
      expect(modules, isNot(contains(ClinicalModule.trauma)));
      expect(modules, isNot(contains(ClinicalModule.burns)));
    });

    test('an Inpatient admission encounter shows all service line modules', () {
      final woman = _patient(Gender.female);
      final inpatEnc = ClinicalService(
        id: 'e-inpat',
        patientId: woman.id,
        type: ServiceType.admission,
        timestamp: _created,
        serviceLineId: 'sl-mixed',
      );

      final modules = ctrl.modulesFor(inpatEnc, woman);
      expect(modules, contains(ClinicalModule.maternity));
      expect(modules, contains(ClinicalModule.stomaClosure));
      expect(modules, contains(ClinicalModule.stumpRevision));
      expect(modules, contains(ClinicalModule.burns));
      expect(modules, contains(ClinicalModule.trauma));
    });
  });
}
