import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/draft_persistence.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/encounter_draft_workspace.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_action_center_widget.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/closed_encounter_banner.dart';

/// A closed encounter - discharged, or cancelled as opened in error - is
/// read-only: no new orders, notes or edits. The database refuses them
/// (20261222200000); these pin that the app does not offer them, and that
/// an addendum to a signed note is still written.

final _at = DateTime(2026, 10, 8, 9);

ClinicalService _visit({DateTime? dischargedAt, DateTime? cancelledAt, bool? noShow}) =>
    ClinicalService(
      id: 'e1',
      patientId: 'p1',
      type: ServiceType.admission,
      timestamp: _at,
      dischargeDateTime: dischargedAt,
      cancelledAt: cancelledAt,
      isNoShow: noShow,
    );

ClinicalEntry _draft({String? parentNoteId}) => ClinicalEntry(
  id: '',
  encounterId: 'e1',
  patientId: 'p1',
  type: ClinicalEntryType.genericNote,
  authorId: 'u1',
  authorName: 'Dr A',
  authorRole: 'Resident',
  status: ClinicalNoteStatus.draft,
  createdAt: _at,
  parentNoteId: parentNoteId,
  genericNote: GenericNoteData(title: 'Note', content: ''),
);

void main() {
  group('isClosed', () {
    test('discharged or cancelled is closed; open, booked or missed is not', () {
      expect(_visit().isClosed, isFalse);
      expect(_visit(dischargedAt: _at).isClosed, isTrue);
      expect(_visit(cancelledAt: _at).isClosed, isTrue);
      // A missed visit is restored when the patient turns up after all.
      expect(_visit(noShow: true).isClosed, isFalse);
    });
  });

  group('the draft workspace on a closed visit', () {
    var closed = true;
    late EncounterDraftWorkspace ws;

    setUp(() {
      Get.reset();
      DraftPersistence.instance = InMemoryDraftPersistence();
      closed = true;
      ws = EncounterDraftWorkspace(
        encounterId: 'e1',
        db: MockDatabaseService(),
        checkpointDelay: Duration.zero,
        isEncounterClosed: () => closed,
      )..onInit();
    });

    tearDown(() {
      ws.onClose();
      Get.reset();
    });

    test('opens no new note', () async {
      expect(await ws.open(_draft()), isFalse);
      expect(ws.hasDraft, isFalse);
    });

    test('still opens an addendum to a signed note', () async {
      expect(await ws.open(_draft(parentNoteId: 'n1')), isTrue);
      expect(ws.hasDraft, isTrue);
    });

    test('opens notes again once the visit is reopened', () async {
      closed = false;
      expect(await ws.open(_draft()), isTrue);
    });
  });

  group('the Orders & Plan tab on a closed visit', () {
    setUp(() => Get.put<DatabaseService>(MockDatabaseService()));
    tearDown(Get.reset);

    Future<void> pump(WidgetTester tester, ClinicalService encounter) async {
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(
        uid: 'u1',
        name: 'Test Clinician',
        email: 't@x.org',
        role: 'doctor',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(auth.permissionsReady, isTrue, reason: 'roles did not load');

      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ClinicalActionCenterWidget(
              encounterId: 'e1',
              encounter: encounter,
              plans: const [],
              actions: const [],
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('an open visit offers new orders and plans', (tester) async {
      await pump(tester, _visit());
      expect(find.byKey(const Key('new-plan-button')), findsOneWidget);
      expect(find.byKey(const Key('quick-order-menu')), findsOneWidget);
    });

    testWidgets('a discharged one offers none', (tester) async {
      await pump(tester, _visit(dischargedAt: _at));
      expect(find.byKey(const Key('new-plan-button')), findsNothing);
      expect(find.byKey(const Key('quick-order-menu')), findsNothing);
      expect(find.byKey(const Key('verbal-order-button')), findsNothing);
    });
  });

  group('the closed banner', () {
    Future<void> pump(WidgetTester tester, ClinicalService encounter, double scale) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(360, 800),
              textScaler: TextScaler.linear(scale),
            ),
            child: Scaffold(body: ClosedEncounterBanner(encounter: encounter)),
          ),
        ),
      );
    }

    testWidgets('says when it closed, and how it is changed, at 200%', (tester) async {
      await pump(tester, _visit(dischargedAt: _at), 2);
      expect(find.textContaining('08 Oct 2026, 09:00'), findsOneWidget);
      expect(find.textContaining('Revert the discharge'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('says a cancelled visit was opened in error', (tester) async {
      await pump(tester, _visit(cancelledAt: _at), 1);
      expect(find.textContaining('opened in error'), findsOneWidget);
    });
  });
}
