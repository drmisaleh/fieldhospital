// A clinical module is a lens: attaching it to a chart binds today's visit to
// the patient's longitudinal pathway (20260916300000) and reveals its tab.
//
// These tests cover the three states that lens can be in - no pathway yet,
// one, or more than one - and the tab-list arithmetic that decides which tabs
// a chart shows. The chart view itself is not pumped: it needs Supabase, auth
// and the whole permission matrix to build one page, which is why
// encounter_route_canonicalisation_test.dart tests its routing the same way.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/service_line.dart';
import 'package:icrc_fieldhospital/data/models/stoma_pathway.dart';
import 'package:icrc_fieldhospital/data/models/stump_pathway.dart';
import 'package:icrc_fieldhospital/data/models/surgical_procedure.dart'
    show Laterality;
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/pathways/stoma_pathway_tab.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/pathways/stump_pathway_tab.dart';

final _created = DateTime(2026, 9, 16);

Patient _patient({Gender gender = Gender.male, String id = 'p1'}) => Patient(
      id: id,
      name: 'Test Patient',
      dateOfBirth: DateTime(1990, 1, 1),
      nationalId: 'N-$id',
      gender: gender,
      phoneNumbers: const [],
      createdAt: _created,
      updatedAt: _created,
    );

ClinicalService _encounter({
  String id = 'e1',
  String? serviceLineId,
  List<ClinicalModule>? modules,
}) =>
    ClinicalService(
      id: id,
      patientId: 'p1',
      type: ServiceType.admission,
      timestamp: _created,
      serviceLineId: serviceLineId,
      modules: modules,
    );

/// The chart's tab list, computed the way EncounterDetailView computes it:
/// The tabs an encounter chart builds for a given set of modules:
/// the fixed seven, then Disposition when there is one, then one tab per module
/// that brings a page. Kept here so the arithmetic is testable without
/// building the view.
List<EncounterTab> _visibleTabs(
  List<ClinicalModule> modules, {
  bool hasDisposition = false,
}) =>
    [
      ...EncounterTab.values.take(7),
      if (hasDisposition) EncounterTab.disposition,
      for (final m in modules)
        if (m.definition.tab != null) m.definition.tab!,
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Which tabs a chart shows', () {
    test('a general chart shows the fixed seven and nothing else', () {
      expect(_visibleTabs(const []), [
        EncounterTab.overview,
        EncounterTab.timeline,
        EncounterTab.notes,
        EncounterTab.charts,
        EncounterTab.medications,
        EncounterTab.diagnoses,
        EncounterTab.orders,
      ]);
    });

    test('a module tab is injected after the fixed seven', () {
      final tabs = _visibleTabs(const [ClinicalModule.stomaClosure]);
      expect(tabs.length, 8);
      expect(tabs.last, EncounterTab.stoma);
      expect(tabs.take(7), EncounterTab.values.take(7),
          reason: 'the first seven must never move, or every jump misroutes');
    });

    test('module tabs come after disposition, not before it', () {
      final tabs = _visibleTabs(const [ClinicalModule.maternity],
          hasDisposition: true);
      expect(tabs[7], EncounterTab.disposition);
      expect(tabs[8], EncounterTab.maternity);
    });

    test('detaching a module takes its tab off the chart', () {
      expect(_visibleTabs(const [ClinicalModule.stumpRevision]).length, 8);
      expect(_visibleTabs(const []).length, 7);
    });

    test('pediatrics and trauma add their tabs now that their pages are implemented', () {
      final tabs = _visibleTabs(const [ClinicalModule.pediatrics, ClinicalModule.trauma]);
      expect(tabs, hasLength(9));
      expect(tabs.contains(EncounterTab.pediatrics), isTrue);
      expect(tabs.contains(EncounterTab.trauma), isTrue);
    });

    test('burns adds one, now that it has a page', () {
      final tabs = _visibleTabs(const [ClinicalModule.burns]);
      expect(tabs.length, 8);
      expect(tabs.last, EncounterTab.burns);
    });

    test('every module that names a tab names one the router knows', () {
      for (final m in ClinicalModule.values) {
        final tab = m.definition.tab;
        if (tab == null) continue;
        expect(EncounterTab.fromSlug(tab.slug), tab,
            reason: '${m.wire} names a slug the router cannot resolve');
      }
    });

    test('a tab is found by its position, never by its enum index', () {
      final tabs = _visibleTabs(const [ClinicalModule.maternity],
          hasDisposition: false);
      expect(tabs.indexOf(EncounterTab.maternity), 7);
      expect(EncounterTab.maternity.index, isNot(7),
          reason: 'this gap is exactly why _goToTab looks the position up');
    });
  });

  group('The pathway lens', () {
    late MockDatabaseService db;

    Future<void> harness(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(1200, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(
        uid: 'u1',
        name: 'Test Clinician',
        email: 't@x.org',
        role: 'doctor',
      );
      Get.put(PatientController(PatientRepository(db)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: child)));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    setUp(Get.reset);
    tearDown(Get.reset);

    testWidgets('offers to start one when the patient has no stoma',
        (tester) async {
      await harness(
        tester,
        StomaPathwayTab(patient: _patient(), encounter: _encounter()),
      );
      expect(find.text('Start a stoma pathway'), findsOneWidget);
      expect(find.text('Pathway so far'), findsNothing);
    });

    testWidgets('starting one records this visit as the operation',
        (tester) async {
      await harness(
        tester,
        StomaPathwayTab(patient: _patient(), encounter: _encounter()),
      );
      await tester.tap(find.text('Start a stoma pathway'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      final stored = await db.getOpenStomaPathwaysStream().first;
      expect(stored, hasLength(1));
      expect(stored.single.creationEncounterId, 'e1',
          reason: 'the pathway has to remember the visit it began at');
      expect(stored.single.status, StomaStatus.diverted);
    });

    testWidgets('binds to the pathway the patient already has, months old',
        (tester) async {
      await harness(
        tester,
        const SizedBox.shrink(),
      );
      await db.addStomaPathway(StomaPathway(
        id: 'st-old',
        patientId: 'p1',
        status: StomaStatus.readyForTakedown,
        clearanceStatus: DistalClearance.clear,
        stomaType: StomaType.ileostomy,
        configuration: StomaConfiguration.loop,
        creationDate: DateTime(2026, 1, 10),
        creationEncounterId: 'e-laparotomy',
        createdAt: _created,
      ));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StomaPathwayTab(
              patient: _patient(), encounter: _encounter(id: 'e-takedown')),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('Start a stoma pathway'), findsNothing,
          reason: 'it must bind to the existing pathway, not offer a second');
      expect(find.text('Loop Ileostomy'), findsOneWidget);
      // Twice: the status chip, and the milestone it has reached on the
      // timeline below it.
      expect(find.text('Ready for takedown'), findsNWidgets(2));
      expect(find.text('Distal loop clear'), findsOneWidget);
      expect(find.text('Pathway so far'), findsOneWidget,
          reason: 'the takedown visit must see the laparotomy months back');
    });

    testWidgets('a bilateral amputee is asked which limb', (tester) async {
      await harness(tester, const SizedBox.shrink());
      await db.addStumpPathway(StumpPathway(
        id: 'sp-l',
        patientId: 'p1',
        laterality: Laterality.left,
        amputationLevel: AmputationLevel.transtibial,
        amputationDate: DateTime(2026, 1, 5),
        createdAt: _created,
      ));
      await db.addStumpPathway(StumpPathway(
        id: 'sp-r',
        patientId: 'p1',
        laterality: Laterality.right,
        amputationLevel: AmputationLevel.transfemoral,
        amputationDate: DateTime(2026, 1, 5),
        createdAt: _created,
      ));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StumpPathwayTab(
              patient: _patient(), encounter: _encounter()),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('Left Transtibial (below knee)'), findsWidgets);
      expect(find.text('Right Transfemoral (above knee)'), findsWidgets,
          reason: 'both limbs must be offered, not just the first');
    });
  });

  group('A module is a lens, not a team', () {
    late MockDatabaseService db;
    late PatientController ctrl;

    setUp(() async {
      Get.reset();
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      ctrl = Get.put(PatientController(PatientRepository(db)));
      await db.addServiceLine(ServiceLine(
        id: 'sl-surg',
        name: 'Surgery',
        code: 'SUR',
        createdAt: _created,
      ));
      await Future<void>.delayed(Duration.zero);
    });

    tearDown(Get.reset);

    test('an open stoma offers the lens but never forces it', () async {
      await db.addStomaPathway(StomaPathway(
        id: 'st1',
        patientId: 'p1',
        creationDate: DateTime(2026, 1, 10),
        createdAt: _created,
      ));
      await Future<void>.delayed(Duration.zero);

      final malariaAdmission = _encounter(serviceLineId: 'sl-surg');
      expect(ctrl.modulesFor(malariaAdmission, _patient()), isEmpty,
          reason: 'a chest infection admission does not need a stoma tab');
      expect(
        ctrl.suggestedModulesFor(malariaAdmission, _patient()),
        contains(ClinicalModule.stomaClosure),
        reason: 'but the clinician should be told the stoma is there',
      );
    });

    test('attaching the lens leaves the team exactly where it was', () async {
      final before = _encounter(serviceLineId: 'sl-surg');
      final after = before.copyWith(modules: const [ClinicalModule.stomaClosure]);
      expect(after.serviceLineId, 'sl-surg');
      expect(after.isOutlier, before.isOutlier);
    });
  });
}
