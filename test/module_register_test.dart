// A module added in Settings may keep a register of the patients it follows
// between visits (20261208200000): a diabetic followed for years, a chronic
// wound dressed for months. These tests defend that an entry is one per
// patient per module, ends only with a reason, falls overdue only while it
// is being followed, shows on the module's page and in the Pathways portal,
// and reaches the queue when its review date has passed.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module_record.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/module_episode.dart';
import 'package:icrc_fieldhospital/data/models/pathway_queue.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/views/pathways_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/composed_module_page.dart';

final _t0 = DateTime(2026, 10, 7, 9);

const _chronic = ClinicalModuleRecord(
  key: 'chronic_disease',
  name: 'Chronic disease',
  description: 'Diabetes, hypertension and other long-term follow-up',
  icon: 'heart_pulse',
  keepsRegister: true,
  registerPhases: ['Newly diagnosed', 'Controlled', 'Not controlled'],
);

const _gynae = ClinicalModuleRecord(key: 'gynaecology', name: 'Gynaecology');

final _chronicModule = ClinicalModule.fromWire('chronic_disease')!;

final _patient = Patient(
  id: 'p1',
  name: 'Followed Patient',
  dateOfBirth: DateTime(1960, 1, 1),
  nationalId: 'N-p1',
  gender: Gender.male,
  phoneNumbers: const [],
  createdAt: _t0,
  updatedAt: _t0,
);

ModuleEpisode _entry({
  String id = '',
  ModuleEpisodeStatus status = ModuleEpisodeStatus.active,
  DateTime? nextDue,
  String? phase,
}) =>
    ModuleEpisode(
      id: id,
      patientId: _patient.id,
      module: _chronicModule,
      status: status,
      phase: phase,
      nextDue: nextDue,
      createdAt: _t0,
    );

void main() {
  tearDown(() {
    ClinicalModuleCatalog.reset();
    Get.reset();
  });

  group('An entry', () {
    test('is overdue only while it is being followed', () {
      final due = _entry(nextDue: _t0.subtract(const Duration(days: 3)));
      expect(due.isOverdue(_t0), isTrue);
      expect(due.copyWith(status: ModuleEpisodeStatus.paused).isOverdue(_t0),
          isFalse,
          reason: 'pausing an entry is how a clinician says so');
      expect(_entry(nextDue: _t0).isOverdue(_t0), isFalse,
          reason: 'due today is not yet overdue');
    });

    test('survives a round trip through the row', () {
      final e = _entry(
          id: 'm1',
          phase: 'Controlled',
          nextDue: DateTime(2026, 11, 4));
      final back = ModuleEpisode.fromMap(e.toMap(), docId: 'm1');
      expect(back.module, _chronicModule);
      expect(back.phase, 'Controlled');
      expect(back.nextDue, DateTime(2026, 11, 4));
      expect(
          ModuleEpisode.fromMap(
                  e.copyWith(coordinatorId: 'n1').toMap(), docId: 'm1')
              .coordinatorId,
          'n1');
      expect(e.toMap()['nextDue'], '2026-11-04',
          reason: 'a date, not a moment: no time zone to shift it a day');
    });

    test('a module that keeps no register defines no phases', () {
      ClinicalModuleCatalog.load([_chronic, _gynae]);
      expect(_chronicModule.definition.keepsRegister, isTrue);
      expect(_chronicModule.definition.registerPhases,
          ['Newly diagnosed', 'Controlled', 'Not controlled']);
      expect(ClinicalModule.fromWire('gynaecology')!.definition.keepsRegister,
          isFalse);
      expect(ClinicalModule.orthopaedics.definition.keepsRegister, isFalse,
          reason: 'a built-in module has its own pathway');
    });
  });

  group('The register', () {
    late MockDatabaseService db;

    setUp(() async {
      Get.reset();
      db = MockDatabaseService();
      ClinicalModuleCatalog.load([_chronic, _gynae]);
    });

    test('holds one open entry per patient per module', () async {
      await db.addModuleEpisode(_entry());
      expect(() => db.addModuleEpisode(_entry()), throwsStateError);
    });

    test("an entry enrolled without a coordinator takes the register's",
        () async {
      ClinicalModuleCatalog.load([
        _chronic.copyWith(registerCoordinatorId: 'n1'),
        _gynae,
      ]);
      await db.addModuleEpisode(_entry());
      expect((await db.getOpenModuleEpisodesStream().first).single.coordinatorId,
          'n1');
    });

    test('refuses a module that keeps none', () async {
      final gynae = ModuleEpisode(
        id: '',
        patientId: _patient.id,
        module: ClinicalModule.fromWire('gynaecology')!,
        createdAt: _t0,
      );
      expect(() => db.addModuleEpisode(gynae), throwsStateError);
    });

    test('an entry ends only with a reason, and then frees the register',
        () async {
      final id = await db.addModuleEpisode(_entry());
      final open = (await db.getOpenModuleEpisodesStream().first).single;
      expect(
          () => db.updateModuleEpisode(
              open.copyWith(status: ModuleEpisodeStatus.closed)),
          throwsStateError);

      await db.updateModuleEpisode(open.copyWith(
          status: ModuleEpisodeStatus.lostToFollowUp,
          closureReason: 'Moved to another district'));
      expect(await db.getOpenModuleEpisodesStream().first, isEmpty);
      expect(id, isNotEmpty);

      await db.addModuleEpisode(_entry());
      expect((await db.getOpenModuleEpisodesStream().first).length, 1,
          reason: 'a patient who comes back is enrolled again');
    });
  });

  test('an overdue review reaches the Pathways queue', () {
    ClinicalModuleCatalog.load([_chronic]);
    final queue = pathwayQueue(now: _t0, moduleEpisodes: [
      _entry(id: 'late', nextDue: _t0.subtract(const Duration(days: 4))),
      _entry(id: 'today', nextDue: _t0),
      _entry(id: 'later', nextDue: _t0.add(const Duration(days: 30))),
      _entry(
          id: 'paused',
          status: ModuleEpisodeStatus.paused,
          nextDue: _t0.subtract(const Duration(days: 40))),
    ]);
    expect(queue.map((i) => i.recordId), ['late', 'today']);
    expect(queue.first.reasons.single.label, 'Review 4d overdue');
    expect(queue.first.module, _chronicModule);
  });

  group('On screen', () {
    late MockDatabaseService db;

    Future<void> setUpApp(WidgetTester tester,
        {Future<void> Function()? seed}) async {
      tester.view.physicalSize = const Size(1280, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      Get.put<PatientRepository>(PatientRepository(db));
      Get.put(PatientSessionRegistry());
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(
        uid: 'u1',
        name: 'Dr. Haddad',
        email: 'd@x.org',
        role: 'doctor',
      );
      auth.userCache['u1'] = auth.user.value!;
      auth.userCache['n1'] = UserProfile(
          uid: 'n1', name: 'Nurse Amal', email: 'n@x.org', role: 'nurse');
      await tester.runAsync(() async {
        await db.addClinicalModule(
            _chronic.copyWith(registerCoordinatorId: 'n1'));
        await db.addPatient(_patient);
        // Seeded before the controller listens: its streams open on it.
        ClinicalModuleCatalog.load([_chronic]);
        await seed?.call();
      });
      Get.put(PatientController(PatientRepository(db)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets("the module's page puts a patient on its register",
        (tester) async {
      await setUpApp(tester);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: ComposedModulePage(
            module: _chronicModule,
            patient: _patient,
            encounter: ClinicalService(
              id: 'e1',
              patientId: _patient.id,
              type: ServiceType.opd,
              timestamp: _t0,
            ),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Chronic disease register'), findsOneWidget);
      await tester.tap(find.byKey(const Key('module-register-enrol')));
      await tester.pumpAndSettle();
      await tester.tap(
          find.byKey(const ValueKey('module-episode-phase-Newly diagnosed')));
      await tester.enterText(
          find.byKey(const Key('module-episode-enrolled-for')),
          'Type 2 diabetes, HbA1c 9.4%');
      await tester.pump();
      await tester.tap(find.byKey(const Key('module-episode-save')));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();

      final stored =
          (await tester.runAsync(() => db.getOpenModuleEpisodesStream().first))!;
      expect(stored.single.phase, 'Newly diagnosed');
      expect(stored.single.coordinatorId, 'n1',
          reason: "the register's usual coordinator is preselected");
      expect(find.textContaining('Nurse Amal'), findsOneWidget);
      expect(stored.single.encounterId, 'e1');
      expect(find.textContaining('Type 2 diabetes, HbA1c 9.4%'), findsOneWidget);
      expect(find.byKey(const Key('module-register-enrol')), findsNothing);

      // Taking them off asks why.
      await tester.tap(find.byKey(const Key('module-register-end')));
      await tester.pumpAndSettle();
      final end = find.byKey(const Key('module-episode-end'));
      expect(tester.widget<FilledButton>(end).onPressed, isNull);
      await tester.enterText(
          find.byKey(const Key('module-episode-end-reason')), 'Moved away');
      await tester.pump();
      await tester.tap(end);
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(
          (await tester.runAsync(() => db.getOpenModuleEpisodesStream().first))!,
          isEmpty);
    });

    testWidgets('the register card fits a phone at 200% text', (tester) async {
      await setUpApp(tester, seed: () async {
        await db.addModuleEpisode(_entry(
            id: 'm1',
            phase: 'Not controlled',
            nextDue: DateTime.now().subtract(const Duration(days: 3))));
      });
      tester.view.physicalSize = const Size(360, 1600);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: ComposedModulePage(
            module: _chronicModule,
            patient: _patient,
            encounter: ClinicalService(
              id: 'e1',
              patientId: _patient.id,
              type: ServiceType.opd,
              timestamp: _t0,
            ),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('(overdue)'), findsOneWidget);
    });

    testWidgets('the Pathways portal lists the register, overdue first',
        (tester) async {
      final second = Patient(
        id: 'p2',
        name: 'Seen Last Month',
        dateOfBirth: DateTime(1970, 1, 1),
        nationalId: 'N-p2',
        gender: Gender.female,
        phoneNumbers: const [],
        createdAt: _t0,
        updatedAt: _t0,
      );
      final now = DateTime.now();
      await setUpApp(tester, seed: () async {
        await db.addPatient(second);
        await db.addModuleEpisode(ModuleEpisode(
          id: 'm2',
          patientId: second.id,
          module: _chronicModule,
          coordinatorId: 'u1',
          nextDue: now.add(const Duration(days: 20)),
          createdAt: _t0,
        ));
        await db.addModuleEpisode(_entry(
            id: 'm1',
            nextDue: now.subtract(const Duration(days: 10)),
            phase: 'Not controlled'));
      });
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: const Scaffold(body: PathwaysPortalTab()),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();

      expect(find.text('Followed Patient'), findsOneWidget,
          reason: 'the overdue review is on the queue');
      expect(find.text('Seen Last Month'), findsNothing);

      await tester.tap(
          find.byKey(const ValueKey('pathways-list-module-chronic_disease')));
      await tester.pump();
      expect(find.text('Chronic disease (2)'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Followed Patient')).dy,
          lessThan(tester.getTopLeft(find.text('Seen Last Month')).dy));

      await tester.tap(find.widgetWithText(ChoiceChip, 'Not controlled'));
      await tester.pump();
      expect(find.text('Seen Last Month'), findsNothing);

      // Back to every phase, then only the signed-in doctor's own patients.
      await tester.tap(find.widgetWithText(ChoiceChip, 'All phases'));
      await tester.pump();
      expect(find.text('My patients (1)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('pathways-register-mine')));
      await tester.pump();
      expect(find.text('Seen Last Month'), findsOneWidget);
      expect(find.text('Followed Patient'), findsNothing);
    });
  });
}
