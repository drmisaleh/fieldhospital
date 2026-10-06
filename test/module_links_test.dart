// A module is reached three ways - its chips on the chart, a portal row, a
// link to its tab - and each used to be able to land somewhere that did not
// explain itself: a portal opened an ER visit on a tab the ER never shows,
// and the chart quietly fell back to Overview. These tests defend the pieces
// that close those gaps: which chart a link picks, what the chart says when
// the module is not on it, and the one module bar all three surfaces share.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_template.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/service_line.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/encounter_module_bar.dart';

final _t0 = DateTime(2026, 10, 6, 9);

Patient _patient(Gender gender, {String id = 'p1'}) => Patient(
      id: id,
      name: 'Test Patient',
      dateOfBirth: DateTime(1996, 1, 1),
      nationalId: 'N-$id',
      gender: gender,
      phoneNumbers: const [],
      createdAt: _t0,
      updatedAt: _t0,
    );

ClinicalService _visit(
  String id,
  ServiceType type, {
  String patientId = 'p1',
  Duration after = Duration.zero,
  bool booked = false,
  bool discharged = false,
  bool cancelled = false,
  String? serviceLineId,
  List<ClinicalModule>? modules,
}) =>
    ClinicalService(
      id: id,
      patientId: patientId,
      type: type,
      timestamp: _t0.add(after),
      isAdmissionScheduled: booked,
      dischargeDateTime: discharged ? _t0.add(const Duration(days: 1)) : null,
      cancelledAt: cancelled ? _t0 : null,
      serviceLineId: serviceLineId,
      modules: modules,
    );

Widget _app(Widget child, {double scale = 1, double width = 800}) =>
    MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, routes) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: routes!,
      ),
      home: Scaffold(
        body: Center(child: SizedBox(width: width, child: child)),
      ),
    );

void main() {
  group('Who a module is for', () {
    test('maternity is for women, and says so', () {
      final def = ClinicalModule.maternity.definition;
      expect(def.availableFor(_patient(Gender.female)), isTrue);
      expect(def.availableFor(_patient(Gender.male)), isFalse);
      expect(def.eligibilitySummary, 'Female only');
    });

    test('a module with no gate is for everybody', () {
      final def = ClinicalModule.physiotherapy.definition;
      expect(def.availableFor(_patient(Gender.male)), isTrue);
      expect(def.eligibilitySummary, 'All patients');
    });
  });

  group("A module's tab", () {
    test('names its module', () {
      expect(ClinicalModuleDefinition.moduleOfTab(EncounterTab.stoma),
          ClinicalModule.stomaClosure);
      expect(ClinicalModuleDefinition.moduleOfTab(EncounterTab.physiotherapy),
          ClinicalModule.physiotherapy);
    });

    test("one of the chart's own tabs names none", () {
      expect(ClinicalModuleDefinition.moduleOfTab(EncounterTab.overview),
          isNull);
      expect(ClinicalModuleDefinition.moduleOfTab(EncounterTab.disposition),
          isNull);
    });
  });

  group('The chart a module link opens', () {
    test('is the latest visit still under way', () {
      final chart = chartForModule([
        _visit('old', ServiceType.admission),
        _visit('new', ServiceType.admission, after: const Duration(hours: 2)),
      ], 'p1', ClinicalModule.physiotherapy);
      expect(chart?.id, 'new');
    });

    test('skips an ER visit for a module the ER does not use', () {
      // Physiotherapy has no ER page: opening the ER visit would land on a
      // tab the chart cannot show.
      final chart = chartForModule([
        _visit('ward', ServiceType.admission),
        _visit('er', ServiceType.er, after: const Duration(hours: 2)),
      ], 'p1', ClinicalModule.physiotherapy);
      expect(chart?.id, 'ward');
    });

    test('keeps an ER visit for a module the ER does use', () {
      final chart = chartForModule([
        _visit('ward', ServiceType.admission),
        _visit('er', ServiceType.er, after: const Duration(hours: 2)),
      ], 'p1', ClinicalModule.mhpss);
      expect(chart?.id, 'er');
    });

    test('ignores visits that are over, never started or not this patient',
        () {
      final chart = chartForModule([
        _visit('done', ServiceType.opd, discharged: true),
        _visit('booked', ServiceType.opd,
            booked: true, after: const Duration(days: 3)),
        _visit('cancelled', ServiceType.opd, cancelled: true),
        _visit('someone-else', ServiceType.opd, patientId: 'p2'),
      ], 'p1', ClinicalModule.stomaClosure);
      expect(chart, isNull, reason: 'between visits, the profile is the place');
    });
  });

  group("A plan template's module", () {
    final now = DateTime(2026, 10, 6);

    test('is stored by its wire value, like every other module', () {
      final template = ClinicalPlanTemplate(
        id: 't1',
        title: 'Loopogram',
        clinicalModule: ClinicalModule.stomaClosure,
        createdAt: now,
        updatedAt: now,
      );
      expect(template.toMap()['clinical_module'], 'stoma_closure');
      expect(ClinicalPlanTemplate.fromMap(template.toMap()).clinicalModule,
          ClinicalModule.stomaClosure);
    });

    test('still reads the Dart name the column used to hold', () {
      final map = ClinicalPlanTemplate(
        id: 't1',
        title: 'Loopogram',
        createdAt: now,
        updatedAt: now,
      ).toMap()
        ..['clinical_module'] = 'stomaClosure';
      expect(ClinicalPlanTemplate.fromMap(map).clinicalModule,
          ClinicalModule.stomaClosure);
    });
  });

  group('The notice on a chart without the requested module', () {
    Future<void> pump(
      WidgetTester tester, {
      required ClinicalModule module,
      required ClinicalService encounter,
      required Patient patient,
      bool canEdit = true,
      double scale = 1,
      double width = 800,
      VoidCallback? onAdd,
    }) =>
        tester.pumpWidget(_app(
          ModuleNotOnChartBanner(
            module: module,
            encounter: encounter,
            patient: patient,
            canEdit: canEdit,
            onAdd: onAdd ?? () {},
            onDismiss: () {},
          ),
          scale: scale,
          width: width,
        ));

    String message(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const ValueKey('module-not-on-chart-message')))
        .data!;

    testWidgets('offers to add a module that fits, and adds it',
        (tester) async {
      var added = false;
      await pump(
        tester,
        module: ClinicalModule.physiotherapy,
        encounter: _visit('e1', ServiceType.admission),
        patient: _patient(Gender.male),
        onAdd: () => added = true,
      );
      expect(message(tester), contains('not on this chart yet'));
      await tester.tap(find.byKey(const ValueKey('module-not-on-chart-add')));
      expect(added, isTrue);
    });

    testWidgets('explains a module this kind of visit does not use',
        (tester) async {
      await pump(
        tester,
        module: ClinicalModule.physiotherapy,
        encounter: _visit('e1', ServiceType.er),
        patient: _patient(Gender.male),
      );
      expect(message(tester), contains('not used on ER visits'));
      expect(find.byKey(const ValueKey('module-not-on-chart-add')),
          findsNothing);
    });

    testWidgets("explains a module the patient can't have", (tester) async {
      await pump(
        tester,
        module: ClinicalModule.maternity,
        encounter: _visit('e1', ServiceType.admission),
        patient: _patient(Gender.male),
      );
      expect(message(tester), contains('female only'));
      expect(find.byKey(const ValueKey('module-not-on-chart-add')),
          findsNothing);
    });

    testWidgets('offers nothing to someone who cannot edit the chart',
        (tester) async {
      await pump(
        tester,
        module: ClinicalModule.physiotherapy,
        encounter: _visit('e1', ServiceType.admission),
        patient: _patient(Gender.male),
        canEdit: false,
      );
      expect(find.byKey(const ValueKey('module-not-on-chart-add')),
          findsNothing);
    });

    testWidgets('fits a phone at 200% text', (tester) async {
      await pump(
        tester,
        module: ClinicalModule.stumpRevision,
        encounter: _visit('e1', ServiceType.admission),
        patient: _patient(Gender.male),
        scale: 2,
        width: 360,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('The module bar', () {
    late MockDatabaseService db;

    setUp(() async {
      Get.reset();
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      Get.put(PatientController(PatientRepository(db)));
      await db.addServiceLine(ServiceLine(
        id: 'sl-ortho',
        name: 'Orthopaedics',
        code: 'ORT',
        capabilities: const [ClinicalModule.physiotherapy],
        createdAt: _t0,
      ));
      await Future<void>.delayed(Duration.zero);
    });

    tearDown(Get.reset);

    Future<ClinicalService> stored(String id) async =>
        (await db.getAllEncountersStream().first).firstWhere((e) => e.id == id);

    testWidgets("asks before taking a module off, and loses the line's set",
        (tester) async {
      final id = await tester.runAsync(() => db.addEncounter(
          _visit('e1', ServiceType.admission, serviceLineId: 'sl-ortho')));
      final encounter = (await tester.runAsync(() => stored(id!)))!;

      await tester.pumpWidget(_app(EncounterModuleBar(
        encounter: encounter,
        patient: _patient(Gender.male),
        canEdit: true,
      )));

      // One tap opens the menu; it does not remove anything.
      await tester.tap(find.text('Physiotherapy'));
      await tester.pumpAndSettle();
      expect(find.text('Take off this chart'), findsOneWidget);
      expect((await tester.runAsync(() => stored(id!)))!.modules, isNull);

      await tester.tap(find.text('Take off this chart'));
      await tester.pumpAndSettle();
      final after = (await tester.runAsync(() => stored(id!)))!;
      expect(after.modules, isEmpty);
      expect(after.moduleSources, {'physiotherapy': ModuleSource.removed},
          reason: 'taken off, so neither the line nor a chip brings it back');
    });

    testWidgets(
        "offers a line's changed modules, and applies them only when asked",
        (tester) async {
      // Opened before Orthopaedics carried Physiotherapy.
      final id = await tester.runAsync(() => db.addEncounter(_visit(
          'e1', ServiceType.admission,
          serviceLineId: 'sl-ortho', modules: const [])));
      final encounter = (await tester.runAsync(() => stored(id!)))!;

      await tester.pumpWidget(_app(EncounterModuleBar(
        encounter: encounter,
        patient: _patient(Gender.male),
        canEdit: true,
      )));

      expect(find.text('Physiotherapy'), findsNothing,
          reason: 'a change to the line does not reach the chart by itself');
      expect(find.text('Orthopaedics: add Physiotherapy'), findsOneWidget);

      await tester.tap(find.text('Orthopaedics: add Physiotherapy'));
      await tester.pumpAndSettle();
      final after = (await tester.runAsync(() => stored(id!)))!;
      expect(after.modules, [ClinicalModule.physiotherapy]);
      expect(after.moduleSources, {'physiotherapy': ModuleSource.line});
    });

    testWidgets('the offer can be waved away', (tester) async {
      await tester.pumpWidget(_app(EncounterModuleBar(
        encounter: _visit('e1', ServiceType.admission,
            serviceLineId: 'sl-ortho', modules: const []),
        patient: _patient(Gender.male),
        canEdit: true,
      )));

      await tester.tap(find.byTooltip('Not now'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('line-module-update')), findsNothing);
    });

    testWidgets("a module's menu says why it is on the chart", (tester) async {
      await tester.pumpWidget(_app(EncounterModuleBar(
        encounter: _visit('e1', ServiceType.admission,
                serviceLineId: 'sl-ortho',
                modules: const [ClinicalModule.physiotherapy])
            .copyWith(
                moduleSources: const {'physiotherapy': ModuleSource.line}),
        patient: _patient(Gender.male),
        canEdit: true,
      )));

      expect(find.byKey(const Key('line-module-update')), findsNothing,
          reason: 'the chart already matches its line');
      await tester.tap(find.text('Physiotherapy'));
      await tester.pumpAndSettle();
      expect(find.text('From the service line'), findsOneWidget);
    });

    testWidgets('a reader who cannot edit sees the modules and no controls',
        (tester) async {
      await tester.pumpWidget(_app(EncounterModuleBar(
        encounter:
            _visit('e1', ServiceType.admission, serviceLineId: 'sl-ortho'),
        patient: _patient(Gender.male),
        canEdit: false,
      )));

      expect(find.text('Physiotherapy'), findsOneWidget);
      expect(find.text('Module'), findsNothing);
      expect(find.byType(PopupMenuButton<String>), findsNothing);
    });

    testWidgets('fits a phone at 200% text', (tester) async {
      await tester.pumpWidget(_app(
        EncounterModuleBar(
          encounter: _visit('e1', ServiceType.admission,
              serviceLineId: 'sl-ortho',
              // No Physiotherapy, so the line's offer is on the bar too.
              modules: const [
                ClinicalModule.burns,
                ClinicalModule.stumpRevision,
                ClinicalModule.trauma,
              ]),
          patient: _patient(Gender.male),
          canEdit: true,
        ),
        scale: 2,
        width: 360,
      ));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('line-module-update')), findsOneWidget);
    });
  });
}
