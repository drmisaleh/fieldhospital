// An operation or a procedure does not go ahead without consent
// (20261117100000): the rule the app reads its badges from, which must be
// the guard's; the mock holding a signed-in user's order as the guard does;
// the "Consent needed" dialog; and an emergency override recorded from the
// sheet.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/consent.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/consents/consent_gate.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/consents/consent_sheet_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/surgery/widgets/surgical_dossier_dashboard_tab.dart';

int _seq = 0;

ConsentRecord _consent(
  String id,
  ConsentOutcome outcome, {
  List<String> actions = const [],
  ConsentKind kind = ConsentKind.surgery,
  bool series = false,
  String? withdraws,
  String encounter = 'e1',
}) => ConsentRecord(
  id: id,
  reference: 'CN-${id.toUpperCase().padRight(6, 'X').substring(0, 6)}',
  patientId: 'p1',
  encounterId: encounter,
  kind: kind,
  procedureDescription: 'x',
  actionIds: actions,
  coversSeries: series,
  outcome: outcome,
  withdrawsId: withdraws,
  decisionMaker: outcome == ConsentOutcome.emergencyNoConsent
      ? ConsentDecisionMaker.none
      : ConsentDecisionMaker.patient,
  obtainedById: 'u1',
  obtainedAt: DateTime(2026, 10, 5, 9),
  seq: ++_seq,
);

ConsentCoverage _coverage(
  List<ConsentRecord> consents, {
  String action = 'op1',
  String category = 'surgery',
}) => ConsentStanding.of(
  actionId: action,
  encounterId: 'e1',
  category: category,
  consents: consents,
).coverage;

final _patient = Patient(
  id: 'p1',
  name: 'Yousef Khaled',
  dateOfBirth: DateTime(1998, 4, 12),
  nationalId: 'T-1',
  gender: Gender.male,
  phoneNumbers: const [],
  createdAt: DateTime(2026, 10, 1),
  updatedAt: DateTime(2026, 10, 1),
);

final _encounter = ClinicalService(
  id: 'e1',
  patientId: 'p1',
  type: ServiceType.admission,
  timestamp: DateTime.utc(2026, 10, 1),
);

ProcedureActionOrder _drain() => ProcedureActionOrder(
  id: 'proc1',
  patientId: 'p1',
  encounterId: 'e1',
  planId: 'plan1',
  createdAt: DateTime(2026, 10, 5),
  updatedAt: DateTime(2026, 10, 5),
  procedureName: 'Chest drain',
  status: 'requested',
);

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

void main() {
  group('what covers an order, as consent_coverage has it', () {
    test('nothing recorded is none', () {
      expect(_coverage(const []), ConsentCoverage.none);
      expect(ConsentCoverage.none.allows, isFalse);
    });

    test('a consent not linked to the order covers nothing', () {
      expect(
        _coverage([_consent('a', ConsentOutcome.given, actions: ['other'])]),
        ConsentCoverage.none,
      );
    });

    test('the latest decides: refused, then given', () {
      final consents = [
        _consent('a', ConsentOutcome.refused, actions: ['op1']),
        _consent('b', ConsentOutcome.given, actions: ['op1']),
      ];
      expect(_coverage(consents), ConsentCoverage.given);
      expect(_coverage(consents.reversed.toList()), ConsentCoverage.given);
      expect(
        _coverage([
          ...consents,
          _consent('c', ConsentOutcome.refused, actions: ['op1']),
        ]),
        ConsentCoverage.refused,
      );
    });

    test('a given consent taken back is withdrawn', () {
      final given = _consent('a', ConsentOutcome.given, actions: ['op1']);
      final standing = ConsentStanding.of(
        actionId: 'op1',
        encounterId: 'e1',
        category: 'surgery',
        consents: [
          given,
          _consent('w', ConsentOutcome.withdrawn, withdraws: 'a'),
        ],
      );
      expect(standing.coverage, ConsentCoverage.withdrawn);
      expect(standing.record?.id, 'a');
      expect(
        standing.refusalFor('surgery'),
        'Consent for this operation was withdrawn (CN-AXXXXX). Ask again and '
        'record it.',
      );
    });

    test('an emergency override lets it go ahead', () {
      expect(
        _coverage([
          _consent('e', ConsentOutcome.emergencyNoConsent, actions: ['op1']),
        ]),
        ConsentCoverage.emergency,
      );
      expect(ConsentCoverage.emergency.allows, isTrue);
    });

    test('a series consent covers operations of its kind, not procedures', () {
      final series = [_consent('s', ConsentOutcome.given, series: true)];
      expect(_coverage(series), ConsentCoverage.given);
      expect(
        _coverage(series, action: 'proc1', category: 'procedure'),
        ConsentCoverage.none,
      );
      expect(
        _coverage(
          [
            _consent(
              's',
              ConsentOutcome.given,
              series: true,
              kind: ConsentKind.procedure,
            ),
          ],
          action: 'proc1',
          category: 'procedure',
        ),
        ConsentCoverage.given,
      );
    });

    test('another encounter\'s consent covers nothing here', () {
      expect(
        _coverage([
          _consent(
            'a',
            ConsentOutcome.given,
            actions: ['op1'],
            encounter: 'e2',
          ),
        ]),
        ConsentCoverage.none,
      );
    });
  });

  group('where the guard holds an order', () {
    test('an operation at check-in and wheels-in, not when corrected', () {
      bool holds(String? from, String to) =>
          ConsentStanding.holds('surgery', from, to);
      expect(holds('scheduled', 'called'), isFalse);
      expect(holds('called', 'preOpCheckedIn'), isTrue);
      expect(holds('preOpCheckedIn', 'inProgress'), isTrue);
      expect(holds('called', 'inProgress'), isTrue);
      expect(holds('postOpRecovery', 'inProgress'), isFalse);
      expect(holds('inProgress', 'preOpCheckedIn'), isFalse);
      expect(holds('scheduled', 'cancelled'), isFalse);
    });

    test('a procedure when it is marked done', () {
      expect(
        ConsentStanding.holds('procedure', 'requested', 'performed'),
        isTrue,
      );
      expect(
        ConsentStanding.holds('procedure', 'requested', 'completed'),
        isTrue,
      );
      expect(
        ConsentStanding.holds('procedure', 'performed', 'completed'),
        isFalse,
      );
      expect(
        ConsentStanding.holds('laboratory', 'requested', 'completed'),
        isFalse,
      );
    });
  });

  group('the mock holds a signed-in user as the guard does', () {
    setUp(Get.reset);
    tearDown(Get.reset);

    test('a procedure waits for its consent', () async {
      final auth = MockAuthService();
      await auth.login('doctor@icrc-hospital.org', '');
      Get.put<AuthService>(auth);
      final db = MockDatabaseService();
      await db.addEncounter(_encounter);
      db.addClinicalActionForTest(_drain());

      Future<void> perform() => db.updateActionStatus(
        collectionName: ActionCategory.procedure.collectionName,
        actionId: 'proc1',
        newStatus: 'performed',
      );
      await expectLater(
        perform(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('No consent is recorded for this procedure'),
          ),
        ),
      );

      await db.recordConsent(
        const ConsentDraft(
          reference: 'CN-PRC222',
          encounterId: 'e1',
          outcome: ConsentOutcome.emergencyNoConsent,
          kind: ConsentKind.procedure,
          procedureDescription: 'Chest drain',
          actionIds: ['proc1'],
          decisionMaker: ConsentDecisionMaker.none,
          emergencyReason: 'Tension pneumothorax',
        ),
      );
      await perform();
    });

    test('nobody signed in is not held, as with a seed', () async {
      final db = MockDatabaseService();
      db.addClinicalActionForTest(_drain());
      await db.updateActionStatus(
        collectionName: ActionCategory.procedure.collectionName,
        actionId: 'proc1',
        newStatus: 'performed',
      );
    });
  });

  group('on screen', () {
    late MockDatabaseService db;

    Future<void> pump(
      WidgetTester tester,
      Widget Function(BuildContext) body,
    ) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      addTearDown(Get.reset);
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(
        uid: 'u1',
        name: 'Dr Sara',
        email: 's@x.org',
        role: 'surgeon',
      );
      final patients = Get.put(PatientController(PatientRepository(db)));
      await tester.runAsync(() async {
        await db.addEncounter(_encounter);
      });
      patients.patients.assignAll([_patient]);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(builder: (c) => Center(child: body(c))),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('a procedure without consent asks for it, and can be left', (
      tester,
    ) async {
      bool? allowed;
      await pump(
        tester,
        (c) => FilledButton(
          key: const Key('go'),
          onPressed: () async => allowed = await ConsentGate.ensure(
            _drain(),
            'performed',
            context: c,
          ),
          child: const Text('Perform'),
        ),
      );
      await tester.tap(find.byKey(const Key('go')));
      await settle(tester);
      expect(find.byKey(const Key('consent-needed')), findsOneWidget);
      expect(
        find.text(
          'No consent is recorded for this procedure. Take consent, or '
          'record an emergency override.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('consent-needed-take')), findsOneWidget);
      expect(find.byKey(const Key('consent-needed-emergency')), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(allowed, isFalse);
    });

    testWidgets('an emergency override is recorded from the sheet', (
      tester,
    ) async {
      await pump(
        tester,
        (c) => FilledButton(
          key: const Key('open'),
          onPressed: () => ConsentSheetDialog.show(
            c,
            patient: _patient,
            encounter: _encounter,
            orders: [_drain()],
            initialActionId: 'proc1',
            emergency: true,
          ),
          child: const Text('Open'),
        ),
      );
      await tester.tap(find.byKey(const Key('open')));
      await settle(tester);
      expect(find.text('Emergency override'), findsWidgets);
      // Nobody decides and nothing is signed.
      expect(find.byKey(const Key('consent-decision-maker')), findsNothing);
      expect(find.byKey(const Key('consent-method')), findsNothing);

      final save = find.byKey(const Key('consent-save'));
      await tester.tap(save);
      await settle(tester);
      expect(
        find.text('Say why the operation could not wait for consent.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('consent-emergency-reason')),
        'Tension pneumothorax, unconscious, no family present',
      );
      await tester.runAsync(() async {
        await tester.tap(save);
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      await settle(tester);

      final list = await tester.runAsync(
        () => db.getEncounterConsentsStream('e1').first,
      );
      final c = list!.single;
      expect(c.outcome, ConsentOutcome.emergencyNoConsent);
      expect(c.kind, ConsentKind.procedure);
      expect(c.actionIds, ['proc1']);
      expect(c.decisionMaker, ConsentDecisionMaker.none);
      expect(c.awaitsCosign, isTrue);
    });

    testWidgets('a badge says where an order stands', (tester) async {
      Future<void> show(ConsentStanding s) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(body: ConsentBadge(s)),
          ),
        );
      }

      await show(ConsentStanding.none);
      expect(find.text('No consent'), findsOneWidget);
      await show(
        ConsentStanding(
          ConsentCoverage.emergency,
          _consent('e', ConsentOutcome.emergencyNoConsent),
        ),
      );
      expect(find.text('Override, unconfirmed'), findsOneWidget);
      expect(
        SurgicalDossierDashboardTab.consentLabel(ConsentStanding.none),
        'None recorded',
      );
    });
  });
}
