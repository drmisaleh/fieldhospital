// A trauma patient's primary survey is a record (20261231500000): written
// once with a time and an author, critical by the same rule as the server,
// corrected by marking it entered in error, and recorded from one card on
// the ER, the Trauma tab and the casualty's resuscitation tab.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/primary_survey.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/trauma/primary_survey_age.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/trauma/primary_survey_card.dart';

final _t0 = DateTime(2026, 10, 10, 14);

PrimarySurvey _survey({
  String id = 's1',
  DateTime? at,
  CatastrophicHaemorrhage? haemorrhage,
  DateTime? tourniquetAt,
  SurveyAirway? airway,
  List<BreathingFinding> breathing = const [],
  SurveyCirculation? circulation,
  int? e,
  int? v,
  int? m,
  bool verbalUntestable = false,
  Avpu? avpu,
  PupilReading? left,
  PupilReading? right,
  List<ExposureFinding> exposure = const [],
  EfastResult? efast,
  List<EfastSite> efastSites = const [],
  DateTime? enteredInErrorAt,
}) => PrimarySurvey(
  id: id,
  patientId: 'p1',
  encounterId: 'e1',
  surveyedAt: at ?? _t0,
  haemorrhage: haemorrhage,
  tourniquetAt: tourniquetAt,
  airway: airway,
  breathing: breathing,
  circulation: circulation,
  gcsEye: e,
  gcsVerbal: v,
  gcsMotor: m,
  gcsVerbalUntestable: verbalUntestable,
  avpu: avpu,
  leftPupil: left,
  rightPupil: right,
  exposure: exposure,
  efast: efast,
  efastSites: efastSites,
  enteredInErrorAt: enteredInErrorAt,
);

void main() {
  group('What makes a survey critical (as primary_survey_is_critical)', () {
    test('a calm survey is not', () {
      final s = _survey(
        haemorrhage: CatastrophicHaemorrhage.none,
        airway: SurveyAirway.patent,
        breathing: const [
          BreathingFinding.normal,
          BreathingFinding.reducedAirEntry,
        ],
        circulation: SurveyCirculation.compensatedShock,
        e: 4,
        v: 5,
        m: 6,
        left: const PupilReading(mm: 3, reactive: true),
        right: const PupilReading(mm: 4, reactive: true),
        efast: EfastResult.equivocal,
      );
      expect(s.criticalFindings, isEmpty);
      expect(s.isCriticalNow, isFalse);
    });

    test('each critical finding says itself', () {
      expect(
        _survey(
          haemorrhage: CatastrophicHaemorrhage.tourniquet,
          tourniquetAt: _t0,
        ).criticalFindings,
        ['Tourniquet on'],
      );
      expect(
        _survey(
          haemorrhage: CatastrophicHaemorrhage.uncontrolled,
        ).criticalFindings,
        ['Uncontrolled haemorrhage'],
      );
      expect(_survey(airway: SurveyAirway.atRisk).criticalFindings, [
        'Airway at risk',
      ]);
      expect(
        _survey(
          breathing: const [BreathingFinding.tensionPtx],
        ).criticalFindings,
        ['Tension pneumothorax'],
      );
      expect(
        _survey(circulation: SurveyCirculation.noCentralPulse).criticalFindings,
        ['No central pulse'],
      );
      expect(_survey(e: 2, v: 2, m: 4).criticalFindings, ['GCS 8']);
      expect(
        _survey(e: 3, v: 2, m: 4).criticalFindings,
        isEmpty,
        reason: 'GCS 9',
      );
      expect(_survey(e: 1, verbalUntestable: true, m: 4).criticalFindings, [
        'Motor score 4',
      ]);
      expect(_survey(avpu: Avpu.pain).criticalFindings, [
        'Responds to pain only',
      ]);
      expect(
        _survey(
          left: const PupilReading(mm: 6),
          right: const PupilReading(mm: 3),
        ).criticalFindings,
        ['Unequal pupils'],
      );
      expect(
        _survey(right: const PupilReading(reactive: false)).criticalFindings,
        ['Fixed pupil'],
      );
      expect(
        _survey(exposure: const [ExposureFinding.hypothermic]).criticalFindings,
        ['Hypothermic'],
      );
      expect(_survey(efast: EfastResult.positive).criticalFindings, [
        'eFAST positive',
      ]);
    });
  });

  group('The record', () {
    test(
      'goes to the server under its column names and comes back the same',
      () {
        final s = _survey(
          haemorrhage: CatastrophicHaemorrhage.tourniquet,
          tourniquetAt: _t0.subtract(const Duration(minutes: 20)),
          airway: SurveyAirway.ett,
          breathing: const [BreathingFinding.haemothorax],
          circulation: SurveyCirculation.decompensatedShock,
          e: 1,
          verbalUntestable: true,
          m: 5,
          left: const PupilReading(mm: 3, reactive: true),
          efast: EfastResult.positive,
          efastSites: const [EfastSite.ruq, EfastSite.pelvis],
        );
        final rpc = s.toRpc();
        expect(rpc['catastrophic_haemorrhage'], 'tourniquet');
        expect(rpc['airway'], 'ett');
        expect(rpc['breathing'], ['haemothorax']);
        expect(rpc['gcs_verbal'], isNull);
        expect(rpc['gcs_verbal_untestable'], isTrue);
        expect(rpc['pupils'], {
          'left': {'mm': 3.0, 'reactive': true},
        });
        expect(rpc['efast_sites'], ['ruq', 'pelvis']);

        final back = PrimarySurvey.fromMap({...s.toMap(), 'is_critical': true});
        expect(back.toRpc(), rpc);
        expect(back.isCritical, isTrue);
        expect(back.gcsText, 'GCS 6T (E1 VT M5)');
      },
    );

    test('says what the server would refuse', () {
      expect(
        _survey(haemorrhage: CatastrophicHaemorrhage.tourniquet).error,
        'Say when the tourniquet went on.',
      );
      expect(
        _survey(
          haemorrhage: CatastrophicHaemorrhage.tourniquet,
          tourniquetAt: _t0.add(const Duration(minutes: 1)),
        ).error,
        isNotNull,
      );
      expect(
        _survey(
          efast: EfastResult.negative,
          efastSites: const [EfastSite.ruq],
        ).error,
        isNotNull,
      );
      expect(_survey(airway: SurveyAirway.patent).error, isNull);
    });

    test('a tourniquet is on until a later survey says otherwise', () {
      final on = _t0.subtract(const Duration(minutes: 40));
      final first = _survey(
        id: 'a',
        haemorrhage: CatastrophicHaemorrhage.tourniquet,
        tourniquetAt: on,
      );
      final later = _survey(
        id: 'b',
        at: _t0.add(const Duration(minutes: 10)),
        airway: SurveyAirway.patent,
      );
      expect(
        tourniquetOnSince([first, later]),
        on,
        reason: 'a survey that does not assess bleeding leaves it on',
      );
      final off = _survey(
        id: 'c',
        at: _t0.add(const Duration(minutes: 20)),
        haemorrhage: CatastrophicHaemorrhage.controlledPressure,
      );
      expect(tourniquetOnSince([first, later, off]), isNull);
      final wrong = _survey(
        id: 'd',
        at: _t0.add(const Duration(minutes: 30)),
        haemorrhage: CatastrophicHaemorrhage.none,
        enteredInErrorAt: _t0,
      );
      expect(
        tourniquetOnSince([first, wrong]),
        on,
        reason: 'a survey entered in error says nothing',
      );
    });
  });

  group('The mock database (as record_primary_survey)', () {
    late MockDatabaseService db;
    final encounter = ClinicalService(
      id: 'e1',
      patientId: 'p1',
      type: ServiceType.er,
      timestamp: _t0,
    );

    setUp(() async {
      Get.reset();
      db = MockDatabaseService();
      await db.addEncounter(encounter);
    });

    test('records once, however often it is sent, and judges it', () async {
      final s = _survey(airway: SurveyAirway.obstructed);
      expect(await db.recordPrimarySurvey(s), 's1');
      expect(await db.recordPrimarySurvey(s), 's1');
      final rows = await db.getPrimarySurveysStream('e1').first;
      expect(rows, hasLength(1));
      expect(rows.single.isCritical, isTrue);
    });

    test('a tourniquet without its time is refused', () async {
      await expectLater(
        db.recordPrimarySurvey(
          _survey(haemorrhage: CatastrophicHaemorrhage.tourniquet),
        ),
        throwsStateError,
      );
    });

    test('entered in error needs a reason, and happens once', () async {
      await db.recordPrimarySurvey(_survey(airway: SurveyAirway.patent));
      await expectLater(
        db.markPrimarySurveyEnteredInError('s1', ' '),
        throwsStateError,
      );
      await db.markPrimarySurveyEnteredInError('s1', 'Wrong patient');
      final row = (await db.getPrimarySurveysStream('e1').first).single;
      expect(row.isEnteredInError, isTrue);
      expect(row.enteredInErrorReason, 'Wrong patient');
      await expectLater(
        db.markPrimarySurveyEnteredInError('s1', 'Again'),
        throwsStateError,
      );
    });

    test('a closed visit takes no new survey', () async {
      await db.addEncounter(
        ClinicalService(
          id: 'e2',
          patientId: 'p1',
          type: ServiceType.er,
          timestamp: _t0,
          dischargeDateTime: _t0.add(const Duration(hours: 2)),
        ),
      );
      final s = PrimarySurvey(
        id: 's9',
        patientId: 'p1',
        encounterId: 'e2',
        surveyedAt: _t0,
        airway: SurveyAirway.patent,
      );
      await expectLater(db.recordPrimarySurvey(s), throwsStateError);
    });
  });

  group('The card', () {
    late MockDatabaseService db;
    final encounter = ClinicalService(
      id: 'e1',
      patientId: 'p1',
      type: ServiceType.er,
      timestamp: _t0,
    );

    Future<void> pump(
      WidgetTester tester, {
      String role = 'doctor',
      List<PrimarySurvey> seed = const [],
      double scale = 1.0,
      Size size = const Size(1000, 1600),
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
      // can() denies everything until the role matrix has loaded.
      auth.rolesMap.assignAll({
        for (final r in MockAuthService.mockRoles) r.id: r,
      });
      auth.rolesLoaded.value = true;
      await tester.runAsync(() async {
        await db.addEncounter(encounter);
        for (final s in seed) {
          await db.recordPrimarySurvey(s);
        }
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, routes) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: routes!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: PrimarySurveyCard(encounter: encounter),
            ),
          ),
        ),
      );
      await tester.pump();
      // Past the auth controller's own loads (roles, users).
      await tester.pump(const Duration(milliseconds: 500));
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

    testWidgets('with nothing recorded, it says so and offers to record', (
      tester,
    ) async {
      await pump(tester);
      expect(
        find.text('No survey recorded on this visit yet.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('primary-survey-record')), findsOneWidget);
    });

    testWidgets(
      'a survey is recorded through the dialog, and its danger shows',
      (tester) async {
        await pump(tester);
        await tester.tap(find.byKey(const Key('primary-survey-record')));
        await settle(tester);

        final save = find.byKey(const Key('primary-survey-save'));
        expect(
          tester.widget<FilledButton>(save).onPressed,
          isNull,
          reason: 'nothing assessed yet',
        );

        // A tourniquet waits for its time.
        await tester.tap(
          find.byKey(const ValueKey('ps-haemorrhage-tourniquet')),
        );
        await tester.pump();
        expect(tester.widget<FilledButton>(save).onPressed, isNull);
        expect(find.text('Say when the tourniquet went on.'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('ps-haemorrhage-controlledPressure')),
        );
        await tester.pump();

        await tester.ensureVisible(
          find.byKey(const ValueKey('ps-airway-obstructed')),
        );
        await tester.tap(find.byKey(const ValueKey('ps-airway-obstructed')));
        await tester.pump();
        expect(
          find.byKey(const Key('primary-survey-critical')),
          findsOneWidget,
        );

        await tester.tap(save);
        await settle(tester);

        final rows = (await tester.runAsync(
          () => db.getPrimarySurveysStream('e1').first,
        ))!;
        expect(rows, hasLength(1));
        expect(rows.single.airway, SurveyAirway.obstructed);
        expect(rows.single.surveyedByName, 'Dr. Haddad');
        await settle(tester);
        expect(find.textContaining('Airway obstructed'), findsOneWidget);
        expect(find.text('Repeat survey'), findsOneWidget);
      },
    );

    testWidgets('a tourniquet in force shows how long it has been on', (
      tester,
    ) async {
      final now = DateTime.now();
      await pump(
        tester,
        seed: [
          _survey(
            at: now.subtract(const Duration(minutes: 5)),
            haemorrhage: CatastrophicHaemorrhage.tourniquet,
            tourniquetAt: now.subtract(const Duration(minutes: 75)),
          ),
        ],
      );
      expect(
        find.byKey(const Key('primary-survey-tourniquet')),
        findsOneWidget,
      );
      expect(
        find.textContaining('Tourniquet on for 1 h 15 min'),
        findsOneWidget,
      );
    });

    testWidgets('who cannot record reads it, and is not offered to record', (
      tester,
    ) async {
      await pump(
        tester,
        role: 'labTech',
        seed: [_survey(airway: SurveyAirway.patent)],
      );
      expect(find.textContaining('Patent'), findsOneWidget);
      expect(find.byKey(const Key('primary-survey-record')), findsNothing);
      expect(
        find.byKey(const Key('primary-survey-latest-error')),
        findsNothing,
      );
    });

    testWidgets('a survey entered in error stays, struck through, with why', (
      tester,
    ) async {
      await pump(
        tester,
        seed: [
          _survey(
            id: 'a',
            at: DateTime.now().subtract(const Duration(minutes: 30)),
            airway: SurveyAirway.patent,
          ),
          _survey(
            id: 'b',
            at: DateTime.now().subtract(const Duration(minutes: 10)),
            airway: SurveyAirway.obstructed,
          ),
        ],
      );
      await tester.tap(find.byKey(const Key('primary-survey-latest-error')));
      await settle(tester);
      await tester.enterText(
        find.byKey(const Key('primary-survey-error-reason')),
        'Wrong bay',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('primary-survey-error-confirm')));
      await settle(tester);
      final rows = (await tester.runAsync(
        () => db.getPrimarySurveysStream('e1').first,
      ))!;
      expect(
        rows.firstWhere((s) => s.id == 'b').enteredInErrorReason,
        'Wrong bay',
      );
      await settle(tester);

      // The earlier survey is the latest again.
      expect(find.textContaining('Airway obstructed'), findsNothing);
      await tester.tap(find.byKey(const Key('primary-survey-earlier')));
      await settle(tester);
      expect(find.text('Entered in error'), findsWidgets);
      expect(find.text('Why: Wrong bay'), findsOneWidget);
    });

    testWidgets('the card and the dialog fit a phone at 200% text', (
      tester,
    ) async {
      await pump(
        tester,
        scale: 2.0,
        size: const Size(360, 800),
        seed: [
          _survey(
            at: DateTime.now().subtract(const Duration(minutes: 5)),
            haemorrhage: CatastrophicHaemorrhage.tourniquet,
            tourniquetAt: DateTime.now().subtract(const Duration(minutes: 30)),
            airway: SurveyAirway.sga,
            breathing: const [
              BreathingFinding.tensionPtx,
              BreathingFinding.haemothorax,
            ],
            e: 2,
            v: 2,
            m: 4,
            left: const PupilReading(mm: 6, reactive: false),
            right: const PupilReading(mm: 3, reactive: true),
          ),
        ],
      );
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(
        find.byKey(const Key('primary-survey-record')),
      );
      await tester.tap(find.byKey(const Key('primary-survey-record')));
      await settle(tester);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('primary-survey-copy')));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('On the ER board', () {
    test('a visit shows its latest survey not entered in error', () {
      final latest = latestSurveyByEncounter([
        _survey(id: 'a', at: _t0, airway: SurveyAirway.patent),
        _survey(
          id: 'b',
          at: _t0.add(const Duration(minutes: 20)),
          airway: SurveyAirway.obstructed,
          enteredInErrorAt: _t0,
        ),
        _survey(id: 'c', at: _t0.add(const Duration(minutes: 10))),
      ]);
      expect(latest['e1']?.id, 'c');
    });

    test('says how long ago', () {
      expect(PrimarySurveyAgeChip.age(const Duration(seconds: 20)), 'just now');
      expect(
        PrimarySurveyAgeChip.age(const Duration(minutes: 25)),
        '25 min ago',
      );
      expect(
        PrimarySurveyAgeChip.age(const Duration(minutes: 130)),
        '2 h 10 min ago',
      );
      expect(PrimarySurveyAgeChip.age(const Duration(hours: 3)), '3 h ago');
    });

    testWidgets('a critical survey is flagged', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: PrimarySurveyAgeChip(
              survey: _survey(airway: SurveyAirway.obstructed),
              now: _t0.add(const Duration(minutes: 25)),
            ),
          ),
        ),
      );
      expect(find.text('Survey 25 min ago · critical'), findsOneWidget);
    });

    test('the mock feed follows the surveys of the visits asked for', () async {
      Get.reset();
      final db = MockDatabaseService();
      await db.addEncounter(
        ClinicalService(
          id: 'e1',
          patientId: 'p1',
          type: ServiceType.er,
          timestamp: _t0,
        ),
      );
      await db.recordPrimarySurvey(_survey(airway: SurveyAirway.patent));
      final latest = await db.watchLatestPrimarySurveys(['e1', 'e9']).first;
      expect(latest.keys, ['e1']);
    });
  });
}
