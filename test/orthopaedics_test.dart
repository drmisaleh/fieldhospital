// Orthopaedics (20261128200000): a fracture, what holds it, and the checks
// it needs. These tests defend what the ward relies on - that a check falls
// due from the last one and not from an edit, that a removed device stops
// owing pin-site care, that the signs of a limb losing its blood supply are
// flagged for review with their reasons, and that the page shows what is
// worrying and what is overdue before anything else.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/checkpoint_form.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/fracture.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/orthopaedics/orthopaedics_tab.dart';

final _t0 = DateTime(2026, 10, 6, 8);

Fracture _femur({
  String id = 'f1',
  int? nvEvery,
  FractureStatus status = FractureStatus.acute,
  bool isOpen = false,
  GustiloGrade? gustilo,
}) =>
    Fracture(
      id: id,
      patientId: 'p1',
      bone: FractureBone.femur,
      segment: FractureSegment.shaft,
      side: FractureSide.left,
      isOpen: isOpen,
      gustiloGrade: gustilo,
      status: status,
      neurovascularEveryHours: nvEvery,
      createdAt: _t0,
    );

FractureFixation _fixator({
  String id = 'x1',
  FixationMethod method = FixationMethod.externalFixator,
  int? pinEvery = 24,
  DateTime? removedAt,
}) =>
    FractureFixation(
      id: id,
      fractureId: 'f1',
      patientId: 'p1',
      method: method,
      appliedAt: _t0,
      removedAt: removedAt,
      pinCount: 6,
      pinCareEveryHours: pinEvery,
    );

FractureObservation _check(
  FractureObservationKind kind, {
  DateTime? at,
  String? fixationId,
  LimbColour? colour,
  DistalPulse? pulse,
  double? refill,
  NerveFunction? sensation,
  NerveFunction? movement,
  bool? passiveStretch,
  int? grade,
  CastCondition? cast,
}) =>
    FractureObservation(
      id: 'o${at?.millisecondsSinceEpoch ?? 0}',
      fractureId: 'f1',
      fixationId: fixationId,
      patientId: 'p1',
      kind: kind,
      observedAt: at ?? _t0,
      colour: colour,
      pulse: pulse,
      capillaryRefillSeconds: refill,
      sensation: sensation,
      movement: movement,
      painOnPassiveStretch: passiveStretch,
      pinSiteGrade: grade,
      castCondition: cast,
    );

void main() {
  group('A fracture', () {
    test('reads the way it is written on a ward', () {
      expect(_femur().label, 'Left femur, shaft');
      expect(_femur().openSummary, 'Closed');
      expect(
        _femur(isOpen: true, gustilo: GustiloGrade.iiiA).openSummary,
        'Open, Gustilo IIIA',
      );
    });

    test('a closed fracture sends no Gustilo grade', () {
      final closed = _femur(gustilo: GustiloGrade.ii);
      expect(closed.toMap()['gustiloGrade'], isNull);
    });

    test('survives the snake_case row the database sends', () {
      final f = Fracture.fromMap({
        'id': 'f9',
        'patient_id': 'p1',
        'bone': 'tibia',
        'segment': 'distal',
        'side': 'right',
        'is_open': true,
        'gustilo_grade': 'IIIB',
        'status': 'healing',
        'weight_bearing': 'partial',
        'neurovascular_every_hours': 4,
        'created_at': _t0.toIso8601String(),
      });
      expect(f.label, 'Right tibia, distal');
      expect(f.gustiloGrade, GustiloGrade.iiiB);
      expect(f.weightBearing, WeightBearing.partial);
      expect(f.neurovascularEveryHours, 4);
    });

    test('united or amputated is the end of it', () {
      expect(_femur(status: FractureStatus.united).isActive, isFalse);
      expect(_femur(status: FractureStatus.nonUnion).isActive, isTrue);
    });
  });

  group('What a check finds', () {
    test('a pink limb with a pulse, sensation and movement is no concern', () {
      final ok = _check(
        FractureObservationKind.neurovascular,
        colour: LimbColour.pink,
        pulse: DistalPulse.present,
        refill: 2,
        sensation: NerveFunction.normal,
        movement: NerveFunction.normal,
        passiveStretch: false,
      );
      expect(ok.finding.level, FindingLevel.normal);
    });

    test('pain on passive stretch is urgent on its own', () {
      final f = _check(
        FractureObservationKind.neurovascular,
        colour: LimbColour.pink,
        pulse: DistalPulse.present,
        passiveStretch: true,
      ).finding;
      expect(f.level, FindingLevel.urgent);
      expect(f.reasons, ['Pain on passive stretch']);
    });

    test('a pale, pulseless limb is urgent, and says why', () {
      final f = _check(
        FractureObservationKind.neurovascular,
        colour: LimbColour.pale,
        pulse: DistalPulse.absent,
        refill: 4,
      ).finding;
      expect(f.level, FindingLevel.urgent);
      expect(
        f.reasons,
        containsAll(
            ['No distal pulse', 'Limb pale', 'Capillary refill over 2 s']),
      );
    });

    test('a slow refill alone is a concern, not an emergency', () {
      final f = _check(
        FractureObservationKind.neurovascular,
        colour: LimbColour.pink,
        pulse: DistalPulse.present,
        refill: 3,
      ).finding;
      expect(f.level, FindingLevel.concern);
    });

    test('pin sites: grade 1-3 is a concern, 4 and up urgent', () {
      expect(_check(FractureObservationKind.pinSite, grade: 0).finding.level,
          FindingLevel.normal);
      expect(_check(FractureObservationKind.pinSite, grade: 2).finding.level,
          FindingLevel.concern);
      expect(_check(FractureObservationKind.pinSite, grade: 4).finding.level,
          FindingLevel.urgent);
    });

    test('a tight cast is urgent', () {
      expect(
        _check(FractureObservationKind.castCheck, cast: CastCondition.tight)
            .finding
            .level,
        FindingLevel.urgent,
      );
    });
  });

  group('Checks that fall due', () {
    test('none are owed when nobody asked for them', () {
      expect(fractureChecksDue(_femur(), const [], const []), isEmpty);
    });

    test('a neurovascular check falls due from the record, then the last one',
        () {
      final f = _femur(nvEvery: 4);
      expect(fractureChecksDue(f, const [], const []).single.dueAt,
          _t0.add(const Duration(hours: 4)));

      final later = _t0.add(const Duration(hours: 3));
      final due = fractureChecksDue(f, const [], [
        _check(FractureObservationKind.neurovascular, at: later),
      ]).single;
      expect(due.dueAt, later.add(const Duration(hours: 4)));
    });

    test('pin-site care falls due per pinned device', () {
      final due = fractureChecksDue(_femur(), [_fixator()], const []).single;
      expect(due.kind, FractureObservationKind.pinSite);
      expect(due.fixation!.id, 'x1');
      expect(due.dueAt, _t0.add(const Duration(hours: 24)));
      expect(due.isOverdueAt(_t0.add(const Duration(hours: 25))), isTrue);
    });

    test('a device taken off, or one without pins, owes nothing', () {
      expect(
        fractureChecksDue(_femur(), [
          _fixator(removedAt: _t0.add(const Duration(days: 1))),
          _fixator(id: 'x2', method: FixationMethod.backslab),
        ], const []),
        isEmpty,
      );
    });

    test('a united fracture owes nothing', () {
      expect(
        fractureChecksDue(
          _femur(nvEvery: 1, status: FractureStatus.united),
          [_fixator()],
          const [],
        ),
        isEmpty,
      );
    });
  });

  group('The Orthopaedics module', () {
    test('is built in, used in all three services, at /ortho', () {
      final def = ClinicalModule.orthopaedics.definition;
      expect(ClinicalModule.builtIns, contains(ClinicalModule.orthopaedics));
      expect(def.page, ModulePage.orthopaedics);
      expect(def.tab, EncounterTab.orthopaedics);
      expect(def.tabSlug, 'ortho');
      expect(def.serviceScopeSummary, 'All Services');
    });

    test('is offered to a patient with a fracture still being treated', () {
      final patient = Patient(
        id: 'p1',
        name: 'Test',
        dateOfBirth: DateTime(1990),
        nationalId: 'N1',
        gender: Gender.male,
        phoneNumbers: const [],
        createdAt: _t0,
        updatedAt: _t0,
      );
      final def = ClinicalModule.orthopaedics.definition;
      expect(
          def.suggestsFor(patient, const ModuleSuggestionContext()), isFalse);
      expect(
        def.suggestsFor(
            patient, const ModuleSuggestionContext(hasOpenFracture: true)),
        isTrue,
      );
    });

    test('is the fracture pathway a checkpoint form can fall due on', () {
      expect(ClinicalModule.orthopaedics.definition.pathway,
          ClinicalPathwayKind.fracture);
      const rule = CheckpointTrigger(
        event: CheckpointEvent.pathwayStarted,
        pathwayKinds: [ClinicalPathwayKind.fracture],
      );
      // 'fracture' is what checkpoint_forms_due_for matches (20261130200000).
      expect(rule.toMap()['pathway_kinds'], ['fracture']);
      expect(CheckpointTrigger.fromMap(rule.toMap()), rule);
    });

    test('its tab address is not a key a composed module may take', () {
      expect(ClinicalModule.keyProblem('ortho'), isNotNull);
    });
  });

  group('The page', () {
    late MockDatabaseService db;

    final patient = Patient(
      id: 'p1',
      name: 'Test Patient',
      dateOfBirth: DateTime(1990),
      nationalId: 'N1',
      gender: Gender.male,
      phoneNumbers: const [],
      createdAt: _t0,
      updatedAt: _t0,
    );
    final encounter = ClinicalService(
      id: 'e1',
      patientId: 'p1',
      type: ServiceType.admission,
      timestamp: _t0,
    );

    Future<void> pump(
      WidgetTester tester, {
      Future<void> Function()? seed,
      String role = 'doctor',
      Size size = const Size(1200, 1600),
      double scale = 1.0,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(
        uid: 'u1',
        name: 'Dr. Haddad',
        email: 'd@x.org',
        role: role,
      );
      await tester.runAsync(() async => seed?.call());
      Get.put(PatientController(PatientRepository(db)));
      await tester.pump();
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, routes) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: routes!,
        ),
        home: Scaffold(
          body: OrthopaedicsTab(patient: patient, encounter: encounter),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    setUp(Get.reset);
    tearDown(() {
      AppToast.clearAll();
      Get.reset();
    });

    testWidgets('with nothing recorded, it says so and offers to record',
        (tester) async {
      await pump(tester);
      expect(find.byKey(const Key('orthopaedics-empty')), findsOneWidget);
      expect(find.byKey(const Key('fracture-add')), findsOneWidget);
    });

    testWidgets('a fracture is recorded through the dialog', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('fracture-add')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('fracture-bone-femur')));
      await tester.pump();
      // A femur has a side, and Save waits for it.
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('fracture-save')))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byKey(const ValueKey('fracture-side-left')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const ValueKey('fracture-nv-4')));
      await tester.tap(find.byKey(const ValueKey('fracture-nv-4')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('fracture-save')));
      await settle(tester);

      final saved = (await tester.runAsync(
              () => db.getFracturesForPatientStream('p1').first))!
          .single;
      expect(saved.label, 'Left femur');
      expect(saved.neurovascularEveryHours, 4);
      expect(saved.encounterId, 'e1');
      await settle(tester);
      expect(find.text('Left femur'), findsWidgets);
    });

    testWidgets('a worrying check and an overdue one come first',
        (tester) async {
      await pump(tester, seed: () async {
        final id = await db.addFracture(_femur(id: ''));
        await db.addFractureFixation(FractureFixation(
          id: 'x1',
          fractureId: id,
          patientId: 'p1',
          method: FixationMethod.externalFixator,
          // On two days ago, never cared for: overdue.
          appliedAt: DateTime.now().subtract(const Duration(days: 2)),
          pinCount: 6,
          pinCareEveryHours: 24,
        ));
        await db.addFractureObservation(FractureObservation(
          id: '',
          fractureId: id,
          patientId: 'p1',
          kind: FractureObservationKind.neurovascular,
          observedAt: DateTime.now(),
          colour: LimbColour.pink,
          pulse: DistalPulse.present,
          painOnPassiveStretch: true,
        ));
      });
      expect(find.byKey(const ValueKey('finding-urgent')), findsOneWidget);
      expect(find.textContaining('Pain on passive stretch'), findsOneWidget);
      expect(find.byKey(const Key('fracture-checks-due')), findsOneWidget);
      expect(find.textContaining('Overdue'), findsOneWidget);
      expect(find.byKey(const ValueKey('fixation-x1')), findsOneWidget);
    });

    testWidgets('a reader without recording rights sees no controls',
        (tester) async {
      await pump(tester, role: 'labTech');
      expect(find.byKey(const Key('fracture-add')), findsNothing);
    });

    testWidgets('the page and its dialog fit a phone at 200% text',
        (tester) async {
      await pump(
        tester,
        size: const Size(360, 800),
        scale: 2.0,
        seed: () async => db.addFracture(_femur(id: '', nvEvery: 2)),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('fracture-add')));
      await settle(tester);
      expect(tester.takeException(), isNull);
    });
  });
}
