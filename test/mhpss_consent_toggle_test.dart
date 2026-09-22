// The consent control on the MHPSS tab.
//
// Granting is an ordinary edit. Withdrawing destroys text that does not come
// back, so it is confirmed first — and the dialog says what will be lost
// rather than asking "are you sure", because a counsellor deciding whether to
// press it needs to see the thing they are about to remove.
//
// The two properties worth defending: a clinician who cannot record MHPSS
// sees no control at all, and a withdrawal that is cancelled changes nothing.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/mhpss_episode.dart';
import 'package:icrc_fieldhospital/data/models/mhpss_session.dart';
import 'package:icrc_fieldhospital/data/models/mhpss_session_note.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/pathways/mhpss_pathway_tab.dart';

final _now = DateTime(2026, 9, 22);

Patient _patient(String id) => Patient(
      id: id,
      name: 'Consent Patient',
      dateOfBirth: DateTime(1990, 1, 1),
      nationalId: 'N-$id',
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: _now,
      updatedAt: _now,
    );

ClinicalService _encounter(String patientId) => ClinicalService(
      id: 'e1',
      patientId: patientId,
      type: ServiceType.admission,
      timestamp: _now,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockDatabaseService db;

  Future<String> seedPatient(WidgetTester tester, String id) async {
    late String newId;
    await tester.runAsync(() async {
      newId = await db.addPatient(_patient(id));
    });
    return newId;
  }

  Future<void> seed(WidgetTester tester, Future<void> Function() body) async {
    await tester.runAsync(body);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  }

  Future<void> pump(WidgetTester tester, {required String role}) async {
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(
      uid: 'u1',
      name: 'Test User',
      email: 't@x.org',
      role: role,
    );
    // can() denies everything until the role matrix has loaded, so a widget
    // test that skips this silently tests the no-permission path.
    auth.rolesMap.assignAll({
      for (final r in MockAuthService.mockRoles) r.id: r,
    });
    auth.rolesLoaded.value = true;

    Get.put(PatientController(PatientRepository(db)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MhpssPathwayTab(
          patient: _patient('p1'),
          encounter: _encounter('p1'),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  }

  MhpssEpisode episode({bool consent = false, String? summary}) =>
      MhpssEpisode(
        id: 'ep1',
        patientId: 'p1',
        status: MhpssStatus.active,
        riskLevel: MhpssRiskLevel.concern,
        consentToShareSummary: consent,
        summaryForChart: summary,
        createdAt: _now,
      );

  setUp(Get.reset);
  tearDown(Get.reset);

  testWidgets('a clinician who cannot record MHPSS sees no control',
      (tester) async {
    await pump(tester, role: 'doctor');
    await seedPatient(tester, 'p1');
    await seed(tester, () => db.addMhpssEpisode(episode()));

    // They see that a decision was taken, and cannot take it themselves.
    expect(find.textContaining('has not agreed'), findsOneWidget);
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.textContaining('Write a summary'), findsNothing);
  });

  testWidgets('a counsellor can record consent', (tester) async {
    await pump(tester, role: 'mhpssCounsellor');
    await seedPatient(tester, 'p1');
    await seed(tester, () => db.addMhpssEpisode(episode()));

    expect(find.byType(SwitchListTile), findsOneWidget);
    final sw = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
    expect(sw.value, isFalse);

    await tester.tap(find.byType(SwitchListTile));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    final stored = (await db.getMhpssEpisodesForPatientStream('p1').first)
        .single;
    expect(stored.consentToShareSummary, isTrue,
        reason: 'granting is an ordinary edit and needs no confirmation');
  });

  testWidgets('withdrawing shows the text that is about to be lost',
      (tester) async {
    await pump(tester, role: 'mhpssCounsellor');
    await seedPatient(tester, 'p1');
    await seed(
        tester,
        () => db.addMhpssEpisode(episode(
            consent: true, summary: 'Supported after a death in the family.')));

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();

    expect(find.text('Stop sharing the summary?'), findsOneWidget);
    // The counsellor deciding needs to see the thing they are removing.
    expect(find.textContaining('Supported after a death'), findsWidgets);
    expect(find.textContaining('cannot be brought back'), findsOneWidget);
    // And the question they would otherwise have to ask, answered.
    expect(find.textContaining('risk level and the safety plan stay'),
        findsOneWidget);
  });

  testWidgets('cancelling a withdrawal changes nothing', (tester) async {
    await pump(tester, role: 'mhpssCounsellor');
    await seedPatient(tester, 'p1');
    await seed(
        tester,
        () => db.addMhpssEpisode(
            episode(consent: true, summary: 'Coping better.')));

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep sharing'));
    await tester.pumpAndSettle();

    final stored =
        (await db.getMhpssEpisodesForPatientStream('p1').first).single;
    expect(stored.consentToShareSummary, isTrue);
    expect(stored.summaryForChart, 'Coping better.');
  });

  testWidgets('confirming a withdrawal takes the summary with it',
      (tester) async {
    await pump(tester, role: 'mhpssCounsellor');
    await seedPatient(tester, 'p1');
    await seed(
        tester,
        () => db.addMhpssEpisode(
            episode(consent: true, summary: 'Coping better.')));

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop sharing'));
    await tester.pumpAndSettle();

    final stored =
        (await db.getMhpssEpisodesForPatientStream('p1').first).single;
    expect(stored.consentToShareSummary, isFalse);
    expect(stored.summaryForChart, isNull);
    expect(stored.isSharingSummary, isFalse);
  });

  testWidgets('withdrawing with nothing written asks nothing', (tester) async {
    // No text to lose, so no dialog to read.
    await pump(tester, role: 'mhpssCounsellor');
    await seedPatient(tester, 'p1');
    await seed(tester, () => db.addMhpssEpisode(episode(consent: true)));

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();

    expect(find.text('Stop sharing the summary?'), findsNothing);
    final stored =
        (await db.getMhpssEpisodesForPatientStream('p1').first).single;
    expect(stored.consentToShareSummary, isFalse);
  });

  testWidgets('an administrator is shown the lock, not the key', (tester) async {
    // The database refuses an admin's read regardless. What this stops is a
    // chart that offers them a button opening nothing, and tells them they
    // are inside a seal they are not.
    await pump(tester, role: 'admin');
    await seedPatient(tester, 'p1');
    await seed(tester, () async {
      final id = await db.addMhpssEpisode(episode(consent: true));
      await db.recordMhpssContact(
        contact: MhpssSession(
          id: '',
          episodeId: id,
          patientId: 'p1',
          contactAt: _now,
          riskLevel: MhpssRiskLevel.concern,
          createdAt: _now,
        ),
        note: MhpssSessionNote(
          id: '',
          sessionId: '',
          narrative: 'Should not be offered to an administrator.',
          authorId: 'u-counsellor',
          authorName: 'Counsellor',
          createdAt: _now,
        ),
      );
    });

    expect(find.textContaining('sealed to the MHPSS team'), findsOneWidget);
    expect(find.textContaining('Open the session note'), findsNothing);
  });

  testWidgets('the summary editor warns who will read it', (tester) async {
    await pump(tester, role: 'mhpssCounsellor');
    await seedPatient(tester, 'p1');
    await seed(tester, () => db.addMhpssEpisode(episode(consent: true)));

    await tester.tap(find.textContaining('Write a summary'));
    await tester.pumpAndSettle();

    // Said on the screen where it matters: this box is not the session note.
    expect(find.textContaining('Everyone who can open this chart'),
        findsOneWidget);
    expect(find.textContaining('not what was said'), findsOneWidget);

    await tester.enterText(find.byType(TextField).last, 'Prefers a female clinician.');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final stored =
        (await db.getMhpssEpisodesForPatientStream('p1').first).single;
    expect(stored.summaryForChart, 'Prefers a female clinician.');
    expect(stored.isSharingSummary, isTrue);
  });

  testWidgets('no editor is offered while consent stands withheld',
      (tester) async {
    // copyWith would drop the text and the database would refuse it, so the
    // control that could produce it is not shown either.
    await pump(tester, role: 'mhpssCounsellor');
    await seedPatient(tester, 'p1');
    await seed(tester, () => db.addMhpssEpisode(episode()));

    expect(find.byType(SwitchListTile), findsOneWidget);
    expect(find.textContaining('Write a summary'), findsNothing);
    expect(find.textContaining('Edit the summary'), findsNothing);
  });
}
