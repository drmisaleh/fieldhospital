// Consent as a record: what record_consent would refuse, said before
// anything is uploaded; the sheet taking a consent signed on the screen or
// on paper; the card and the record afterwards; and the sheet at the
// largest text size on a phone.

import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/consent.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/storage_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/consents/consent_sheet_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/consents/encounter_consents_card.dart';

final _encounter = ClinicalService(
  id: 'e1',
  patientId: 'p1',
  type: ServiceType.admission,
  timestamp: DateTime.utc(2026, 10, 1),
  icrcId: 'ICRC-0001',
);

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

const _evidence = ConsentEvidence(
  role: ConsentEvidenceRole.decisionMaker,
  path: 'p1/CN-ABC234-decision_maker-1.png',
  sha256: 'aaaa',
  contentType: 'image/png',
);

ConsentDraft _draft({
  ConsentOutcome outcome = ConsentOutcome.given,
  String? templateId = 't1',
  String? language = 'en',
  String procedure = 'Right below-knee amputation',
  ConsentDecisionMaker decisionMaker = ConsentDecisionMaker.patient,
  String? proxyName,
  String? relationship,
  String? capacity,
  ConsentMethod? method = ConsentMethod.onScreen,
  ConsentMark? mark = ConsentMark.signature,
  String? witness,
  List<ConsentEvidence> evidence = const [_evidence],
  String? withdrawsId,
  String? emergencyReason,
  ConsentKind? kind,
}) => ConsentDraft(
  reference: 'CN-ABC234',
  encounterId: 'e1',
  outcome: outcome,
  templateId: templateId,
  language: language,
  procedureDescription: procedure,
  decisionMaker: decisionMaker,
  decisionMakerName: proxyName,
  relationship: relationship,
  capacityNote: capacity,
  method: method,
  mark: mark,
  witnessName: witness,
  evidence: evidence,
  withdrawsId: withdrawsId,
  emergencyReason: emergencyReason,
  kind: kind,
);

ConsentRecord _record({
  String id = 'c1',
  String reference = 'CN-AAA222',
  ConsentOutcome outcome = ConsentOutcome.given,
  String? withdrawsId,
  String obtainedBy = 'u1',
  int minute = 0,
}) {
  final emergency = outcome == ConsentOutcome.emergencyNoConsent;
  return ConsentRecord(
    id: id,
    reference: reference,
    patientId: 'p1',
    encounterId: 'e1',
    kind: ConsentKind.amputation,
    shownTitle: 'Consent for amputation',
    shownBody: 'I have been told why.',
    shownRisks: const ['Bleeding', 'Infection'],
    risksDiscussed: const ['Bleeding'],
    procedureDescription: 'Right below-knee amputation',
    outcome: outcome,
    withdrawsId: withdrawsId,
    decisionMaker: emergency
        ? ConsentDecisionMaker.none
        : ConsentDecisionMaker.patient,
    method: emergency ? null : ConsentMethod.paper,
    emergencyReason: emergency ? 'Unconscious, bleeding' : null,
    obtainedById: obtainedBy,
    obtainedByName: 'Dr Sara',
    obtainedAt: DateTime(2026, 10, 5, 9, minute),
  );
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

void main() {
  group('what record_consent would refuse', () {
    test('a complete consent signed on the screen is accepted', () {
      expect(_draft().error(), isNull);
    });

    test('the form, its language and what is consented to are needed', () {
      expect(
        _draft(templateId: null).error(),
        'Choose the consent form that was explained.',
      );
      expect(
        _draft(language: null).error(),
        'Choose the language it was explained in.',
      );
      expect(
        _draft(procedure: '  ').error(),
        contains('Say what is consented'),
      );
    });

    test('someone deciding for the patient is named, with why', () {
      expect(
        _draft(decisionMaker: ConsentDecisionMaker.guardian).error(),
        contains('Name the person deciding'),
      );
      expect(
        _draft(
          decisionMaker: ConsentDecisionMaker.guardian,
          proxyName: 'Khaled',
          relationship: 'father',
          capacity: '9 years old',
        ).error(),
        isNull,
      );
    });

    test('a thumbprint is taken on paper, and witnessed', () {
      expect(
        _draft(mark: ConsentMark.thumbprint, witness: 'Amal').error(),
        'A thumbprint is taken on the paper form.',
      );
      expect(
        _draft(
          method: ConsentMethod.paper,
          mark: ConsentMark.thumbprint,
          evidence: const [
            ConsentEvidence(
              role: ConsentEvidenceRole.page,
              path: 'p1/x.jpg',
              sha256: 'a',
              contentType: 'image/jpeg',
            ),
          ],
        ).error(),
        'Name the witness.',
      );
    });

    test('a refusal is witnessed', () {
      expect(
        _draft(outcome: ConsentOutcome.refused).error(),
        'Name the witness.',
      );
      expect(
        _draft(outcome: ConsentOutcome.refused, witness: 'Amal').error(),
        isNull,
      );
    });

    test('the evidence matches how it was signed', () {
      expect(
        _draft(method: ConsentMethod.paper).error(),
        'Photograph the signed form before saving.',
      );
      expect(
        _draft(evidence: const []).error(),
        contains('signs on the screen'),
      );
      // A spoken consent is signed by the witness, not the patient.
      expect(
        _draft(mark: ConsentMark.verbalWitnessed, witness: 'Amal').error(),
        'The witness signs on the screen.',
      );
      // Before anything is uploaded, the evidence is not asked for.
      expect(_draft(evidence: const []).error(withEvidence: false), isNull);
    });

    test('an emergency override says why, and nobody decides', () {
      ConsentDraft override({String? reason}) => _draft(
        outcome: ConsentOutcome.emergencyNoConsent,
        templateId: null,
        language: null,
        kind: ConsentKind.surgery,
        decisionMaker: ConsentDecisionMaker.none,
        method: null,
        mark: null,
        evidence: const [],
        emergencyReason: reason,
      );
      expect(
        override().error(),
        'Say why the operation could not wait for consent.',
      );
      expect(
        override(reason: 'Unconscious, haemorrhagic shock').error(),
        isNull,
      );
    });

    test('a withdrawal names the consent it takes back', () {
      expect(
        _draft(outcome: ConsentOutcome.withdrawn, templateId: null).error(),
        'Say which consent is being withdrawn.',
      );
      expect(
        _draft(
          outcome: ConsentOutcome.withdrawn,
          templateId: null,
          language: null,
          withdrawsId: 'c1',
        ).error(),
        isNull,
      );
    });

    test('the wire leaves out what was not given', () {
      final rpc = _draft(proxyName: '  ', witness: ' Amal ').toRpc();
      expect(rpc['outcome'], 'given');
      expect(rpc['decision_maker'], 'patient');
      expect(rpc['method'], 'on_screen');
      expect(rpc['witness_name'], 'Amal');
      expect(rpc.containsKey('decision_maker_name'), isFalse);
      expect(rpc.containsKey('emergency_reason'), isFalse);
      expect(rpc['evidence'], [
        {
          'role': 'decision_maker',
          'path': 'p1/CN-ABC234-decision_maker-1.png',
          'sha256': 'aaaa',
          'content_type': 'image/png',
        },
      ]);
    });

    test('references are printable and never use 0, O, 1 or I', () {
      final random = Random(7);
      for (var i = 0; i < 200; i++) {
        final ref = ConsentDraft.newReference(random);
        expect(ConsentDraft.referencePattern.hasMatch(ref), isTrue, reason: ref);
        expect(ref.substring(3), isNot(matches(RegExp('[01IO]'))));
      }
    });
  });

  group('reading the record', () {
    test('a consent reads its text as shown, from the row', () {
      final r = ConsentRecord.fromMap({
        'reference': 'CN-AAA222',
        'patientId': 'p1',
        'encounterId': 'e1',
        'kind': 'amputation',
        'language': 'ar',
        'textShown': {
          'title': 'الموافقة على بتر طرف',
          'body': 'شُرح لي',
          'risks': ['نزيف'],
        },
        'risksDiscussed': ['نزيف'],
        'procedureDescription': 'Right below-knee amputation',
        'outcome': 'given',
        'decisionMaker': 'guardian',
        'decisionMakerName': 'Khaled',
        'relationship': 'father',
        'method': 'paper',
        'mark': 'thumbprint',
        'evidence': [
          {
            'role': 'page',
            'path': 'p1/a.jpg',
            'sha256': 'a',
            'content_type': 'image/jpeg',
          },
          {'role': 'nonsense', 'path': 'p1/b.jpg'},
        ],
        'obtainedBy': 'u1',
        'obtainedAt': '2026-10-05T09:00:00Z',
      }, docId: 'c1');
      expect(r.heading, 'الموافقة على بتر طرف');
      expect(r.shownRisks, ['نزيف']);
      expect(r.decidedBy, 'Khaled (father)');
      expect(r.mark, ConsentMark.thumbprint);
      expect(r.evidence.single.role, ConsentEvidenceRole.page);
      expect(r.obtainedAt, DateTime.utc(2026, 10, 5, 9));
    });

    test('a later withdrawal takes a consent back', () {
      final records = [
        _record(),
        _record(
          id: 'c2',
          reference: 'CN-BBB333',
          outcome: ConsentOutcome.withdrawn,
          withdrawsId: 'c1',
        ),
      ];
      expect(ConsentRecord.withdrawnIds(records), {'c1'});
    });

    test('a template offers English first, then Arabic', () {
      const t = ConsentTemplate(
        id: 't',
        code: 'x',
        kind: ConsentKind.surgery,
        title: {'fr': 'Consentement', 'ar': 'موافقة', 'en': 'Consent'},
        body: {'fr': 'b', 'ar': 'b', 'en': 'b'},
      );
      expect(t.languages, ['en', 'ar', 'fr']);
      expect(t.name, 'Consent');
    });
  });

  group('private storage', () {
    test(
      'an object is stored by path, read back, and never replaced',
      () async {
        final storage = MockStorageService();
        final bytes = Uint8List.fromList([1, 2, 3]);
        final path = await storage.uploadPrivate(
          'consents',
          'p1/a.png',
          bytes,
          'image/png',
        );
        expect(path, 'p1/a.png');
        expect(
          await storage.downloadData(
            const StoredObject(
              bucket: 'consents',
              path: 'p1/a.png',
              isPublic: false,
            ),
          ),
          bytes,
        );
        expect(
          () =>
              storage.uploadPrivate('consents', 'p1/a.png', bytes, 'image/png'),
          throwsStateError,
        );
      },
    );
  });

  group('the sheet', () {
    late MockDatabaseService db;

    Future<void> pump(
      WidgetTester tester, {
      Size size = const Size(1200, 1600),
      double scale = 1.0,
    }) async {
      tester.view.physicalSize = size;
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
      await tester.pump(const Duration(milliseconds: 500));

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
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  key: const Key('open'),
                  onPressed: () => ConsentSheetDialog.show(
                    context,
                    patient: _patient,
                    encounter: _encounter,
                    templates: patients.consentTemplates.toList(),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('open')));
      await settle(tester);
    }

    Future<void> tap(WidgetTester tester, String key) async {
      final finder = find.byKey(Key(key));
      await tester.ensureVisible(finder);
      await tester.pump();
      await tester.tap(finder);
      await settle(tester);
    }

    Future<void> sign(WidgetTester tester, String padKey) async {
      final pad = find.byKey(Key(padKey));
      await tester.ensureVisible(pad);
      await tester.pump();
      final area = find
          .descendant(of: pad, matching: find.byType(RawGestureDetector))
          .first;
      final centre = tester.getCenter(area);
      await tester.dragFrom(
        centre - const Offset(60, 0),
        const Offset(120, 12),
      );
      await settle(tester);
    }

    testWidgets(
      'a consent signed on the screen is recorded with its signature',
      (tester) async {
        await pump(tester);
        await tap(tester, 'consent-template-amputation');
        await tester.enterText(
          find.byKey(const Key('consent-procedure')),
          'Right below-knee amputation',
        );
        await tap(tester, 'consent-method-on_screen');
        await tap(tester, 'consent-mark-signature');
        await sign(tester, 'consent-pad-decider');

        final save = find.byKey(const Key('consent-save'));
        await tester.ensureVisible(save);
        await tester.pump();
        // The signature becomes a PNG, which the engine draws for real.
        await tester.runAsync(() async {
          await tester.tap(save);
          await Future<void>.delayed(const Duration(milliseconds: 800));
        });
        await settle(tester);

        expect(find.byKey(const Key('consent-error')), findsNothing);
        final list = await tester.runAsync(
          () => db.getEncounterConsentsStream('e1').first,
        );
        final c = list!.single;
        expect(c.outcome, ConsentOutcome.given);
        expect(c.kind, ConsentKind.amputation);
        expect(c.method, ConsentMethod.onScreen);
        expect(c.language, 'en');
        expect(c.shownTitle, 'Consent for amputation');
        expect(c.evidence.single.role, ConsentEvidenceRole.decisionMaker);
        expect(c.evidence.single.path, startsWith('p1/${c.reference}-'));
        expect(c.evidence.single.sha256, hasLength(64));
      },
    );

    testWidgets('on paper, saving waits for the photograph', (tester) async {
      await pump(tester);
      await tap(tester, 'consent-template-surgery_general');
      await tester.enterText(
        find.byKey(const Key('consent-procedure')),
        'Laparotomy',
      );
      await tap(tester, 'consent-method-paper');
      await tap(tester, 'consent-mark-thumbprint');
      await tester.enterText(find.byKey(const Key('consent-witness')), 'Amal');
      await tap(tester, 'consent-save');
      expect(
        find.text('Photograph the signed form before saving.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('consent-print')), findsOneWidget);
    });

    testWidgets('a thumbprint is offered only on paper', (tester) async {
      await pump(tester);
      await tap(tester, 'consent-method-on_screen');
      expect(find.byKey(const Key('consent-mark-thumbprint')), findsNothing);
      await tap(tester, 'consent-method-paper');
      expect(find.byKey(const Key('consent-mark-thumbprint')), findsOneWidget);
    });

    testWidgets('a refusal is not saved without its witness', (tester) async {
      await pump(tester);
      await tap(tester, 'consent-outcome-refused');
      await tap(tester, 'consent-template-amputation');
      await tester.enterText(
        find.byKey(const Key('consent-procedure')),
        'Above-knee amputation',
      );
      await tap(tester, 'consent-method-on_screen');
      await tap(tester, 'consent-mark-signature');
      await tap(tester, 'consent-save');
      expect(find.text('Name the witness.'), findsOneWidget);
      expect(find.text('Record refusal'), findsOneWidget);
    });

    testWidgets('the Arabic text reads right to left', (tester) async {
      await pump(tester);
      await tap(tester, 'consent-template-amputation');
      await tap(tester, 'consent-language-ar');
      final title = find.text('الموافقة على بتر طرف');
      expect(title, findsOneWidget);
      expect(Directionality.of(tester.element(title)), TextDirection.rtl);
    });

    testWidgets('the sheet fits a phone at 200% text', (tester) async {
      await pump(tester, size: const Size(360, 800), scale: 2.0);
      await tap(tester, 'consent-template-amputation');
      await tap(tester, 'consent-decision-maker-guardian');
      await tap(tester, 'consent-method-on_screen');
      await tap(tester, 'consent-mark-verbal_witnessed');
      expect(find.byKey(const Key('consent-pad-witness')), findsOneWidget);
      expect(find.byKey(const Key('consent-pad-decider')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('the card and the record', () {
    Widget host(Widget child) => MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

    testWidgets('a withdrawn consent reads as withdrawn', (tester) async {
      await tester.pumpWidget(
        host(
          ConsentsCard(
            consents: [
              _record(),
              _record(
                id: 'c2',
                reference: 'CN-BBB333',
                outcome: ConsentOutcome.withdrawn,
                withdrawsId: 'c1',
                minute: 30,
              ),
            ],
          ),
        ),
      );
      expect(find.text('Withdrawn'), findsOneWidget);
      expect(find.text('Withdrawal'), findsOneWidget);
      expect(find.text('Takes back CN-AAA222'), findsOneWidget);
      expect(find.textContaining('1 withdrawn'), findsOneWidget);
    });

    testWidgets('an override waits for a second doctor, never its own', (
      tester,
    ) async {
      final override = _record(outcome: ConsentOutcome.emergencyNoConsent);
      Future<void> open(String me) async {
        await tester.pumpWidget(
          host(
            ConsentDetailDialog(
              key: ValueKey(me),
              record: override,
              all: [override],
              canCosign: true,
              currentUserId: me,
              storage: MockStorageService(),
            ),
          ),
        );
        await tester.pump();
      }

      await open('u1');
      expect(find.text('Emergency, awaiting confirmation'), findsOneWidget);
      expect(find.byKey(const Key('consent-cosign')), findsNothing);
      await open('u2');
      expect(find.byKey(const Key('consent-cosign')), findsOneWidget);
    });
  });
}
