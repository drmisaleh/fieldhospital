import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/blood_compatibility.dart';
import 'package:icrc_fieldhospital/data/models/blood_unit.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/bloodbank/widgets/blood_group_dialog.dart';

// The two-sample rule is only a control if the person recording the second
// sample can see that the first one did not settle anything. These are about
// what the screen says, as much as what it writes.

BloodGroupResult result(
  String specimen, {
  AboGroup abo = AboGroup.a,
  RhD rh = RhD.positive,
  bool antibody = false,
}) =>
    BloodGroupResult(
      id: 'r_$specimen',
      patientId: 'p1',
      abo: abo,
      rh: rh,
      specimenId: specimen,
      determinedAt: DateTime(2026, 9, 16, 9),
      antibodyScreenPositive: antibody,
      antibodySpecificity: antibody ? 'anti-K' : null,
    );

void main() {
  group('where a patient stands', () {
    test('nothing on file says what can still be given', () {
      final standing = BloodGroupStanding.of(const []);
      expect(standing.isConfirmed, isFalse);
      expect(standing.headline, 'No group on file');
      expect(standing.detail, contains('O negative red cells or AB plasma'));
    });

    test('one sample is named as not yet confirmed, not as a group', () {
      final standing = BloodGroupStanding.of([result('S1')]);
      expect(standing.isConfirmed, isFalse);
      expect(standing.headline, contains('not yet confirmed'));
      expect(standing.detail, contains('independently drawn'));
    });

    test('two agreeing samples confirm, and say how many', () {
      final standing = BloodGroupStanding.of([result('S1'), result('S2')]);
      expect(standing.isConfirmed, isTrue);
      expect(standing.headline, 'Confirmed A+');
      expect(standing.detail, startsWith('2 agreeing samples'));
    });

    test('the same tube twice does not confirm anything', () {
      final standing = BloodGroupStanding.of([result('S1'), result('s1')]);
      expect(standing.isConfirmed, isFalse);
      expect(standing.detail, contains('independently drawn'));
    });

    test('a disagreement is called out, not lumped in with incomplete', () {
      // This is the mislabelled tube. It must not read the same as "we are
      // still waiting for the second sample".
      final standing = BloodGroupStanding.of(
          [result('S1'), result('S2', abo: AboGroup.b)]);
      expect(standing.isConfirmed, isFalse);
      expect(standing.headline, 'Samples disagree');
      expect(standing.detail, contains('not this patient'));
      expect(standing.colour, const Color(0xFFDC2626));
    });

    test('RhD must agree too, not only ABO', () {
      final standing = BloodGroupStanding.of(
          [result('S1'), result('S2', rh: RhD.negative)]);
      expect(standing.headline, 'Samples disagree');
    });

    test('a positive antibody screen is carried into the headline detail', () {
      final standing = BloodGroupStanding.of(
          [result('S1'), result('S2', antibody: true)]);
      expect(standing.isConfirmed, isTrue);
      expect(standing.detail, contains('antibody screen positive'));
    });
  });

  group('recording a group', () {
    setUp(Get.reset);
    tearDown(Get.reset);

    Future<void> open(WidgetTester tester, String patientId) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showDialog<bool>(
                context: context,
                builder: (_) => RecordBloodGroupDialog(
                    patientId: patientId, patientName: 'Test Patient'),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('the first sample does not confirm, and the screen says so',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);

      await open(tester, 'p1');
      expect(find.byKey(const Key('bg-unconfirmed')), findsOneWidget);
      expect(find.text('No group on file'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('bg-specimen')), 'SPEC-1');
      await tester.tap(find.byKey(const Key('bg-save')));
      await tester.pumpAndSettle();

      // Still open, still unconfirmed, and the one result is listed.
      expect(find.byKey(const Key('bg-unconfirmed')), findsOneWidget);
      expect(find.textContaining('not yet confirmed'), findsOneWidget);
      expect(find.textContaining('SPEC-1'), findsWidgets);
      expect((await db.getBloodGroupsStream().first), hasLength(1));
    });

    testWidgets('the same tube twice is refused in the server\'s words',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      await tester.runAsync(() async {
        await db.recordBloodGroup(
            patientId: 'p1',
            abo: AboGroup.o,
            rh: RhD.positive,
            specimenId: 'SPEC-1');
      });

      await open(tester, 'p1');
      await tester.enterText(find.byKey(const Key('bg-specimen')), 'spec-1');
      await tester.tap(find.byKey(const Key('bg-save')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('bg-error')), findsOneWidget);
      expect(find.textContaining('independent draw'), findsWidgets);
      expect((await db.getBloodGroupsStream().first), hasLength(1),
          reason: 'nothing was written');
    });

    testWidgets('a second agreeing sample confirms and closes', (tester) async {
      tester.view.physicalSize = const Size(1200, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      await tester.runAsync(() async {
        await db.recordBloodGroup(
            patientId: 'p1',
            abo: AboGroup.o,
            rh: RhD.positive,
            specimenId: 'SPEC-1');
      });

      await open(tester, 'p1');
      expect(find.textContaining('not yet confirmed'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('bg-specimen')), 'SPEC-2');
      await tester.tap(find.byKey(const Key('bg-save')));
      await tester.pumpAndSettle();

      // Confirmed, so the dialog closes.
      expect(find.byKey(const Key('bg-save')), findsNothing);
      final groups = await db.getBloodGroupsStream().first;
      expect(groups, hasLength(2));
      expect(BloodCompatibility.confirm(groups)?.groupLabel, 'O+');
    });

    testWidgets('a positive antibody screen needs its specificity named',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Get.put<DatabaseService>(MockDatabaseService());

      await open(tester, 'p1');
      await tester.enterText(find.byKey(const Key('bg-specimen')), 'SPEC-1');
      await tester.tap(find.byKey(const Key('bg-antibody')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('bg-save')));
      await tester.pumpAndSettle();

      expect(find.text('Name the antibody found.'), findsOneWidget);
    });
  });
}
