// The ward's pin-site care list (20261129200000). A device's pin sites fall
// due their interval after the last care, which the fixation row keeps so
// the ward never streams every observation. These tests defend the count
// (from the last care, forward only), what is left off (devices taken off,
// unpinned ones, united fractures, anything beyond the next 12 hours), the
// due/overdue boundaries, and recording care from the ward itself.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/fracture.dart';
import 'package:icrc_fieldhospital/data/models/standing_order_schedule.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/ward_pin_care_due.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

final _now = DateTime(2026, 10, 7, 9);

Fracture _fracture({String id = 'f1', FractureStatus? status}) => Fracture(
      id: id,
      patientId: 'p1',
      bone: FractureBone.tibia,
      side: FractureSide.right,
      status: status ?? FractureStatus.acute,
      createdAt: _now.subtract(const Duration(days: 3)),
    );

FractureFixation _device({
  String id = 'x1',
  String fractureId = 'f1',
  FixationMethod method = FixationMethod.externalFixator,
  int? every = 24,
  DateTime? appliedAt,
  DateTime? lastCare,
  int? lastGrade,
  DateTime? removedAt,
}) =>
    FractureFixation(
      id: id,
      fractureId: fractureId,
      patientId: 'p1',
      method: method,
      appliedAt: appliedAt ?? _now.subtract(const Duration(days: 3)),
      removedAt: removedAt,
      pinCount: 4,
      pinCareEveryHours: every,
      lastPinCareAt: lastCare,
      lastPinSiteGrade: lastGrade,
    );

void main() {
  group('When pin-site care falls due', () {
    test('its interval after the last care', () {
      final items = pinCareDue(
        [_device(lastCare: _now.subtract(const Duration(hours: 20)))],
        [_fracture()],
        now: _now,
      );
      expect(items.single.dueAt, _now.add(const Duration(hours: 4)));
    });

    test('after the device went on, when it has never been cared for', () {
      final on = _now.subtract(const Duration(hours: 30));
      final items =
          pinCareDue([_device(appliedAt: on)], [_fracture()], now: _now);
      expect(items.single.dueAt, on.add(const Duration(hours: 24)));
      expect(items.single.stateAt(_now), DueState.overdue);
    });

    test('due from two hours before, overdue after, upcoming before that', () {
      PinCareDue at(Duration fromNow) => PinCareDue(
            fixation: _device(),
            fracture: _fracture(),
            dueAt: _now.add(fromNow),
          );
      expect(at(const Duration(hours: 3)).stateAt(_now), DueState.upcoming);
      expect(at(const Duration(hours: 2)).stateAt(_now), DueState.due);
      expect(at(Duration.zero).stateAt(_now), DueState.due);
      expect(at(const Duration(minutes: -1)).stateAt(_now), DueState.overdue);
    });

    test('nothing for a device taken off, unpinned, or with no interval', () {
      expect(
        pinCareDue([
          _device(id: 'off', removedAt: _now),
          _device(id: 'cast', method: FixationMethod.cast),
          _device(id: 'none', every: null),
        ], [_fracture()], now: _now),
        isEmpty,
      );
    });

    test('nothing for a fracture that has united', () {
      expect(
        pinCareDue([_device()], [_fracture(status: FractureStatus.united)],
            now: _now),
        isEmpty,
      );
    });

    test('nothing beyond the next 12 hours, and soonest first', () {
      final items = pinCareDue([
        _device(
            id: 'later', lastCare: _now.subtract(const Duration(hours: 13))),
        _device(id: 'far', lastCare: _now),
        _device(
            id: 'sooner', lastCare: _now.subtract(const Duration(hours: 23))),
      ], [_fracture()], now: _now);
      expect(items.map((i) => i.fixation.id), ['sooner', 'later']);
    });

    test("the chart counts from the row's last care too", () {
      final due = fractureChecksDue(
        _fracture(),
        [_device(lastCare: _now.subtract(const Duration(hours: 1)))],
        const [],
      ).single;
      expect(due.dueAt, _now.add(const Duration(hours: 23)));
    });
  });

  group('The last care on the row', () {
    test('is read from the database and never sent back', () {
      final x = FractureFixation.fromMap({
        'id': 'x1',
        'fracture_id': 'f1',
        'patient_id': 'p1',
        'method': 'externalFixator',
        'applied_at': _now.toIso8601String(),
        'last_pin_care_at': _now.toIso8601String(),
        'last_pin_site_grade': 2,
      });
      expect(x.lastPinCareAt, isNotNull);
      expect(x.lastPinSiteGrade, 2);
      expect(x.toMap().containsKey('lastPinCareAt'), isFalse);
    });

    test('moves forward only, as the trigger does', () async {
      final db = MockDatabaseService();
      await db.addFractureFixation(_device());
      Future<FractureFixation> stored() async =>
          (await db.getPinnedFixationsStream().first).single;

      await db.addFractureObservation(FractureObservation(
        id: '',
        fractureId: 'f1',
        fixationId: 'x1',
        patientId: 'p1',
        kind: FractureObservationKind.pinSite,
        observedAt: _now,
        pinSiteGrade: 1,
      ));
      expect((await stored()).lastPinCareAt, _now);

      await db.addFractureObservation(FractureObservation(
        id: '',
        fractureId: 'f1',
        fixationId: 'x1',
        patientId: 'p1',
        kind: FractureObservationKind.pinSite,
        observedAt: _now.subtract(const Duration(days: 1)),
        pinSiteGrade: 5,
      ));
      final after = await stored();
      expect(after.lastPinCareAt, _now,
          reason: 'a late entry is not the latest');
      expect(after.lastPinSiteGrade, 1);
    });
  });

  group('The ward card', () {
    late MockDatabaseService db;

    Future<void> pump(
      WidgetTester tester,
      List<PinCareDue> items, {
      String role = 'nurse',
      Size size = const Size(1000, 900),
      double scale = 1.0,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(
          uid: 'u1', name: 'Nurse Amal', email: 'n@x.org', role: role);
      for (final i in items) {
        await tester.runAsync(() => db.addFractureFixation(i.fixation));
      }
      Get.put(PatientController(PatientRepository(db)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, routes) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: routes!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: WardPinCareDueCard(
              items: items,
              now: _now,
              patientOf: (_) => 'Test Patient',
              bedOf: (_) => '4',
              encounterOf: (_) => 'e1',
            ),
          ),
        ),
      ));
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

    List<PinCareDue> overdue() => pinCareDue(
          [
            _device(
              lastCare: _now.subtract(const Duration(hours: 27)),
              lastGrade: 1,
            ),
          ],
          [_fracture()],
          now: _now,
        );

    testWidgets('lists an overdue device with its last care', (tester) async {
      await pump(tester, overdue());
      expect(find.text('Test Patient · Bed 4'), findsOneWidget);
      expect(find.text('overdue by 3h'), findsOneWidget);
      expect(find.text('last 27h ago, grade 1'), findsOneWidget);
      expect(find.text('1 to care for now'), findsOneWidget);
    });

    testWidgets('care is recorded from the ward', (tester) async {
      await pump(tester, overdue());
      await tester.tap(find.byKey(const Key('pin-care-record-x1')));
      await settle(tester);
      // The device is already chosen; pick the grade and save.
      await tester.tap(find.byKey(const ValueKey('pin-grade-0')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('fracture-observation-save')));
      await settle(tester);

      final x = (await tester.runAsync(
              () => db.getPinnedFixationsStream().first))!
          .single;
      expect(x.lastPinSiteGrade, 0);
      expect(x.lastPinCareAt, isNotNull);
    });

    testWidgets('someone who cannot record sees the list only',
        (tester) async {
      await pump(tester, overdue(), role: 'labTech');
      expect(find.byKey(const Key('pin-care-record-x1')), findsNothing);
      expect(find.text('Test Patient · Bed 4'), findsOneWidget);
    });

    testWidgets('says so when nothing is due', (tester) async {
      await pump(tester, const []);
      expect(find.text('No pin-site care due in the next 12 hours.'),
          findsOneWidget);
    });

    testWidgets('fits a phone at 200% text', (tester) async {
      await pump(tester, overdue(), size: const Size(360, 800), scale: 2.0);
      expect(tester.takeException(), isNull);
    });
  });
}
