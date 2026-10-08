import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/lab_draw_schedule.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/ward_draws_due.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/order_row.dart';

/// The ward's timed draws by round, and a timed draw on its own row.
class _DrawDb extends MockDatabaseService {
  final drawn = <String>[];
  final stopped = <(String, String)>[];

  @override
  Future<void> advanceLabSpecimen({
    required String labRequestId,
    required LabSpecimenStage to,
    String? notes,
  }) async =>
      drawn.add(labRequestId);

  @override
  Future<int> stopLabSeries(String seriesId, String reason) async {
    stopped.add((seriesId, reason));
    return 2;
  }
}

LabActionOrder _lab(
  String id,
  String patientId,
  DateTime drawAt, {
  List<String> tests = const ['FBC'],
  String? seriesId,
}) =>
    LabActionOrder(
      id: id,
      patientId: patientId,
      encounterId: 'enc-$patientId',
      planId: 'plan1',
      createdAt: drawAt.subtract(const Duration(hours: 8)),
      updatedAt: drawAt.subtract(const Duration(hours: 8)),
      tests: tests,
      drawAt: drawAt,
      seriesId: seriesId,
      seriesIndex: seriesId == null ? null : 2,
      seriesCount: seriesId == null ? null : 3,
      seriesEveryHours: seriesId == null ? null : 24,
    );

void main() {
  tearDown(Get.reset);

  Future<_DrawDb> signIn(WidgetTester tester, String role) async {
    final db = _DrawDb();
    Get.put<DatabaseService>(db);
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Amal', email: 'a@x.org', role: role);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return db;
  }

  Widget host(Widget child, {double scale = 1}) => GetMaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, routes) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: routes!,
        ),
        home: Scaffold(body: SingleChildScrollView(child: child)),
      );

  testWidgets("the round lists every patient's draws, and draws them in one pass", (tester) async {
    final db = await signIn(tester, 'nurse');
    final now = DateTime.now();
    final round =
        DateTime(now.year, now.month, now.day, now.hour, now.minute).add(const Duration(minutes: 10));
    final rounds = drawRounds([
      _lab('a1', 'amina', round),
      _lab('a2', 'amina', round, tests: ['U&E']),
      _lab('b1', 'basel', round, tests: ['CRP']),
      _lab('later', 'amina', round.add(const Duration(hours: 6))),
    ], now: now);
    await tester.pumpWidget(host(WardDrawsDueCard(
      rounds: rounds,
      patientOf: (d) => d.patientId == 'amina' ? 'Amina Yusuf' : 'Basel Haddad',
      bedOf: (d) => d.patientId == 'amina' ? '4' : null,
    )));

    expect(find.text('3 to draw now'), findsOneWidget);
    expect(find.text('Amina Yusuf · Bed 4'), findsNWidgets(2), reason: 'this round, and the later one');
    expect(find.text('FBC, U&E'), findsOneWidget, reason: "one patient's draws are one draw");
    expect(find.text('due now'), findsOneWidget);

    await tester.tap(find.byKey(Key('draw-round-all-${round.toIso8601String()}')));
    await tester.pump(const Duration(seconds: 3));
    expect(db.drawn, ['a1', 'a2', 'b1']);
    // The later round is not the nurse's to draw yet.
    expect(find.byKey(const Key('draw-mark-later')), findsNothing);
  });

  testWidgets("a round's time is the hospital's clock, not the device's", (tester) async {
    await signIn(tester, 'nurse');
    // As the app holds them: on the device's clock.
    final now = DateTime.utc(2030, 1, 1, 5).toLocal();
    final round = DateTime.utc(2030, 1, 1, 6).toLocal();
    await tester.pumpWidget(host(WardDrawsDueCard(
      rounds: drawRounds([_lab('a1', 'amina', round)], now: now),
      patientOf: (_) => 'Amina Yusuf',
      bedOf: (_) => '4',
      now: now,
      offset: const Duration(hours: 3),
    )));
    expect(find.textContaining('09:00'), findsWidgets, reason: '06:00 UTC is 09:00 at UTC+3');
  });

  testWidgets('it lays out at 200% text on a phone', (tester) async {
    await signIn(tester, 'nurse');
    tester.view.physicalSize = const Size(360, 1400);
    final now = DateTime.now();
    await tester.pumpWidget(host(
      WardDrawsDueCard(
        rounds: drawRounds([
          _lab('a1', 'amina', now.add(const Duration(minutes: 5)),
              tests: ['Full blood count', 'Urea and electrolytes', 'C-reactive protein']),
          _lab('b1', 'basel', now.add(const Duration(minutes: 5))),
        ], now: now),
        patientOf: (_) => 'Amina Abdulrahman Yusuf',
        bedOf: (_) => '12',
      ),
      scale: 2,
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('drawing a scheduled draw early is asked about', (tester) async {
    final db = await signIn(tester, 'nurse');
    final draw = _lab('a1', 'amina', DateTime.now().add(const Duration(hours: 8)));
    await tester.pumpWidget(host(OrderRow(action: draw)));
    expect(find.textContaining('Draw at'), findsOneWidget);

    await tester.tap(find.byKey(const Key('action-step-a1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('early-draw-dialog')), findsOneWidget);
    await tester.tap(find.text('Keep scheduled'));
    await tester.pumpAndSettle();
    expect(db.drawn, isEmpty);

    await tester.tap(find.byKey(const Key('action-step-a1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-early-draw')));
    await tester.pump(const Duration(seconds: 3));
    expect(db.drawn, ['a1']);
  });

  testWidgets('a series draw says which, and whoever places orders may stop the series',
      (tester) async {
    final db = await signIn(tester, 'doctor');
    final draw = _lab('a2', 'amina', DateTime.now().add(const Duration(hours: 8)), seriesId: 's1');
    await tester.pumpWidget(host(OrderRow(action: draw)));
    expect(find.textContaining('2 of 3'), findsOneWidget);

    await tester.tap(find.byKey(const Key('action-secondary-step-a2')));
    await tester.pumpAndSettle();
    final confirm = find.byKey(const Key('confirm-stop-series'));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull, reason: 'a reason is needed');
    await tester.enterText(find.byKey(const Key('stop-series-reason')), 'Hb stable');
    await tester.pump();
    await tester.tap(confirm);
    await tester.pump(const Duration(seconds: 3));
    expect(db.stopped, [('s1', 'Hb stable')]);
  });

  testWidgets('a nurse is not offered Stop series', (tester) async {
    await signIn(tester, 'nurse');
    final draw = _lab('a2', 'amina', DateTime.now().add(const Duration(hours: 8)), seriesId: 's1');
    await tester.pumpWidget(host(OrderRow(action: draw)));
    expect(find.byKey(const Key('action-secondary-step-a2')), findsNothing);
  });
}
