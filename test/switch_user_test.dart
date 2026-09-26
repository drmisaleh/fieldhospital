import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/staff_credentials.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/badge_auth_client.dart';
import 'package:icrc_fieldhospital/data/services/device_settings.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/switch_user_controller.dart';
import 'package:icrc_fieldhospital/ui/features/auth/widgets/shared_device_host.dart';
import 'package:icrc_fieldhospital/ui/features/auth/widgets/switch_user_panel.dart';
import 'package:icrc_fieldhospital/data/models/surface_layout.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/controllers/tabs_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/controllers/surface_layout_store.dart';
import 'package:icrc_fieldhospital/ui/widgets/authorized.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Switching the person on a shared device, without closing anything.
/// See docs/shared-device-auth-design.md.
class _Harness {
  final MockAuthService mockAuth;
  final AuthController auth;
  final DeviceSettings settings;
  final MockBadgeAuthClient client;
  final SwitchUserController ctrl;
  final IssuedBadge nurseBadge;

  _Harness(
    this.mockAuth,
    this.auth,
    this.settings,
    this.client,
    this.ctrl,
    this.nurseBadge,
  );
}

Future<_Harness> _harness() async {
  SharedPreferences.setMockInitialValues({});
  final mockAuth = MockAuthService(); // signed in as the admin
  final auth = Get.put(AuthController(AuthRepository(mockAuth)));
  final settings = Get.put(DeviceSettings());
  await settings.load();
  final client = MockBadgeAuthClient(mockAuth);
  final ctrl = Get.put(
    SwitchUserController(client: client, auth: auth, settings: settings),
  );
  final nurseBadge = await mockAuth.issueBadge('nurse1');
  mockAuth.mockCredentials['nurse1'] = MockStaffCredential(pin: '2580');
  return _Harness(mockAuth, auth, settings, client, ctrl, nurseBadge);
}

/// Types a PIN in a plain test. The mock loads the role matrix after a real
/// 150 ms delay, and adopting a session may wait for it, so give it time.
Future<void> _typePin(SwitchUserController ctrl, String pin) async {
  for (final d in pin.split('')) {
    ctrl.addDigit(d);
  }
  await Future<void>.delayed(const Duration(milliseconds: 500));
}

/// The same inside a widget test, where time only moves when pumped.
Future<void> _typePinW(
  WidgetTester tester,
  SwitchUserController ctrl,
  String pin,
) async {
  for (final d in pin.split('')) {
    ctrl.addDigit(d);
  }
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Stands in for the camera: whatever is handed to [scan] is "seen".
ValueChanged<String>? _fakeCameraSees;

Widget _fakeScanner(
  BuildContext context,
  bool front,
  ValueChanged<String> onDetected,
) {
  _fakeCameraSees = onDetected;
  return const Center(child: Text('camera'));
}

/// Records whether the outgoing clinician's pending screen arrangement was sent
/// before their session ended.
class _SpySurfaceLayoutStore implements SurfaceLayoutStore {
  bool pending = false;
  int flushes = 0;
  int clears = 0;

  @override
  bool get hasPendingWrites => pending;

  @override
  Future<void> flush() async {
    flushes++;
    pending = false;
  }

  @override
  void clearAll() => clears++;

  @override
  Object? errorFor(String surfaceKey) => null;

  @override
  bool isPrimed(String surfaceKey) => false;

  @override
  Future<void> prime(String surfaceKey) async {}

  @override
  SurfaceLayout? read(String surfaceKey) => null;

  @override
  Future<void> reset(String surfaceKey) async {}

  @override
  void write(SurfaceLayout layout) => pending = true;
}

void main() {
  setUp(() => SwitchUserPanel.debugScannerBuilder = _fakeScanner);
  tearDown(() {
    SwitchUserPanel.debugScannerBuilder = null;
    _fakeCameraSees = null;
    Get.reset();
  });

  group('the flow', () {
    test('scan, confirm, PIN: the nurse becomes the user in place', () async {
      final h = await _harness();
      expect(h.auth.user.value!.uid, 'admin1');
      final seen = <String?>[];
      final worker = ever(h.auth.user, (u) => seen.add(u?.uid));

      await h.ctrl.onScanned(h.nurseBadge.qrData);
      expect(h.ctrl.stage.value, SwitchStage.pin);
      expect(h.ctrl.identity.value!.name, 'Nurse Clara Barton');

      await _typePin(h.ctrl, '2580'); // the 4th digit submits by itself

      expect(h.auth.user.value!.uid, 'nurse1');
      expect(h.ctrl.stage.value, SwitchStage.scanning);
      expect(h.ctrl.completedSwitches.value, 1);
      expect(
        seen,
        isNot(contains(null)),
        reason: 'never passes through signed-out',
      );
      expect(
        h.client.previousTokensSeen,
        ['mock-access-admin1'],
        reason: 'the outgoing session is handed over to be revoked',
      );
      worker.dispose();
    });

    test('a QR code that is not a badge is refused on the spot', () async {
      final h = await _harness();
      await h.ctrl.onScanned('https://example.org/menu');
      expect(h.ctrl.stage.value, SwitchStage.scanning);
      expect(h.ctrl.error.value, contains('not a staff badge'));
    });

    test(
      'a wrong PIN keeps the person on the PIN pad and counts down',
      () async {
        final h = await _harness();
        await h.ctrl.onScanned(h.nurseBadge.qrData);
        await _typePin(h.ctrl, '1111');
        expect(h.ctrl.stage.value, SwitchStage.pin);
        expect(h.ctrl.error.value, contains('4 attempts left'));
        expect(h.ctrl.pin.value, isEmpty);
        expect(h.ctrl.rejections.value, 1);
        expect(h.auth.user.value!.uid, 'admin1');
      },
    );

    test(
      'the fifth wrong PIN locks the badge and frees the pad for the next person',
      () async {
        final h = await _harness();
        await h.ctrl.onScanned(h.nurseBadge.qrData);
        for (var i = 0; i < 5; i++) {
          await _typePin(h.ctrl, '1111');
        }
        expect(h.ctrl.stage.value, SwitchStage.scanning);
        expect(h.ctrl.identity.value, isNull);
        expect(h.ctrl.error.value, contains('locked until'));
        expect(h.auth.user.value!.uid, 'admin1');
      },
    );

    test('revoked badges and badges without a PIN stop at the scan', () async {
      final h = await _harness();
      await h.mockAuth.revokeBadge(h.nurseBadge.badgeId, 'Lost');
      await h.ctrl.onScanned(h.nurseBadge.qrData);
      expect(h.ctrl.error.value, contains('revoked'));

      final doctorBadge = await h.mockAuth.issueBadge('doctor1');
      await h.ctrl.onScanned(doctorBadge.qrData);
      expect(h.ctrl.stage.value, SwitchStage.scanning);
      expect(h.ctrl.error.value, contains('No PIN is set'));
    });

    test('the printed number and backup code work without a camera', () async {
      final h = await _harness();
      h.ctrl.showManualEntry();
      await h.ctrl.submitManual('abc', 'nope');
      expect(h.ctrl.stage.value, SwitchStage.manualEntry);
      expect(h.ctrl.error.value, contains('backup code'));

      final code = h.nurseBadge.manualCode;
      await h.ctrl.submitManual(
        h.nurseBadge.badgeNo.replaceAll('-', '').toLowerCase(),
        '${code.substring(0, 4).toLowerCase()}-${code.substring(4)}',
      );
      expect(h.ctrl.stage.value, SwitchStage.pin);
    });

    test('a temporary PIN leads straight to choosing a new one', () async {
      final h = await _harness();
      final temp = await h.mockAuth.resetStaffPin('nurse1');
      await h.ctrl.onScanned(h.nurseBadge.qrData);
      await _typePin(h.ctrl, temp);
      expect(h.auth.user.value!.uid, 'nurse1');
      expect(h.ctrl.pendingPinChange.value, isTrue);
    });

    test('open charts, tabs and the route are untouched by a switch', () async {
      final h = await _harness();
      final navigations = <String>[];
      final released = <String>[];
      final tabs = Get.put(
        TabsController(
          rememberTabs: false,
          navigate: navigations.add,
          notify: (_, _) {},
          focusSession: (_) {},
          releaseSession: released.add,
          hasUnsavedWork: (_) => true,
        ),
      );
      tabs.syncLocation('/patients/p1');
      tabs.syncLocation('/patients/p2/encounters/e9');
      final before = tabs.tabs.map((t) => t.id).toList();
      final active = tabs.activeId.value;

      await h.ctrl.onScanned(h.nurseBadge.qrData);
      await _typePin(h.ctrl, '2580');

      expect(h.auth.user.value!.uid, 'nurse1');
      expect(tabs.tabs.map((t) => t.id).toList(), before);
      expect(tabs.activeId.value, active);
      expect(navigations, isEmpty);
      expect(released, isEmpty);
    });
  });

  group('idle lock', () {
    testWidgets(
      'locks after the idle time, then signs out after the hard limit',
      (tester) async {
        final h = await _harness();
        await tester.pump(const Duration(seconds: 1)); // role and user caches
        await h.settings.setSharedDeviceMode(true);
        await tester.pump();
        expect(h.ctrl.softLockArmed, isTrue);
        expect(h.ctrl.hardSignOutArmed, isTrue);

        await tester.pump(const Duration(minutes: 2));
        h.ctrl.registerActivity(); // someone touches the screen
        await tester.pump(const Duration(minutes: 2, seconds: 59));
        expect(
          h.ctrl.isLocked.value,
          isFalse,
          reason: 'activity reset the clock',
        );

        await tester.pump(const Duration(seconds: 2));
        expect(h.ctrl.isLocked.value, isTrue);
        expect(
          h.auth.user.value,
          isNotNull,
          reason: 'a lock is not a sign-out',
        );

        h.ctrl.registerActivity(); // tapping the lock screen does not count
        await tester.pump(const Duration(minutes: 27));
        await tester.pump(
          const Duration(seconds: 1),
        ); // the mock logout's latency
        expect(h.auth.user.value, isNull);
        expect(h.ctrl.isLocked.value, isFalse);
      },
    );

    testWidgets('a personal device never locks by itself', (tester) async {
      final h = await _harness();
      await tester.pump(const Duration(seconds: 1));
      expect(h.settings.sharedDeviceMode.value, isFalse);
      expect(h.ctrl.softLockArmed, isFalse);
      await tester.pump(const Duration(hours: 2));
      expect(h.ctrl.isLocked.value, isFalse);
      expect(h.auth.user.value, isNotNull);
    });

    testWidgets(
      'the lock covers the app, and a badge unlocks it with the chart still there',
      (tester) async {
        // A ward tablet in portrait, so the whole PIN pad is on screen.
        tester.view.physicalSize = const Size(1200, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final h = await _harness();
        final navKey = GlobalKey<NavigatorState>();
        var chartTaps = 0;
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navKey,
            builder: (context, child) =>
                SharedDeviceHost(navigatorKey: navKey, child: child!),
            home: Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => chartTaps++,
                  child: const Text('Chart for patient P-1'),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));

        h.ctrl.lockNow();
        await tester.pump();
        expect(find.text('Device locked'), findsOneWidget);

        await tester.tap(
          find.text('Chart for patient P-1'),
          warnIfMissed: false,
        );
        expect(chartTaps, 0, reason: 'nothing under the lock can be operated');

        _fakeCameraSees!(h.nurseBadge.qrData);
        await tester.pump();
        await tester.pump();
        expect(find.text('Nurse Clara Barton'), findsOneWidget);

        for (final d in ['2', '5', '8', '0']) {
          await tester.tap(find.text(d));
          await tester.pump();
        }
        await tester.pump(const Duration(seconds: 1));

        expect(find.text('Device locked'), findsNothing);
        expect(find.text('Chart for patient P-1'), findsOneWidget);
        expect(h.auth.user.value!.uid, 'nurse1');
        await tester.tap(find.text('Chart for patient P-1'));
        expect(chartTaps, 1);
        await tester.pump(const Duration(seconds: 4)); // let the snackbar go
      },
    );
  });

  group('back button', () {
    testWidgets(
      'does nothing while locked, and navigates again once unlocked',
      (tester) async {
        var locked = true;
        var pops = 0;
        final dispatcher = LockAwareBackButtonDispatcher(
          isLocked: () => locked,
        );
        Future<bool> pop() {
          pops++;
          return SynchronousFuture<bool>(true);
        }

        dispatcher.addCallback(pop);
        addTearDown(() => dispatcher.removeCallback(pop));

        expect(await dispatcher.didPopRoute(), isTrue, reason: 'consumed');
        expect(pops, 0, reason: 'the router never saw it');

        locked = false;
        expect(await dispatcher.didPopRoute(), isTrue);
        expect(pops, 1);
      },
    );
  });

  group('the panel', () {
    testWidgets('a keyboard-wedge barcode reader works like the camera', (
      tester,
    ) async {
      final h = await _harness();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showSwitchUserSheet(context),
                child: const Text('Switch'),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Switch'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Switch user'), findsOneWidget);

      for (final ch in h.nurseBadge.qrData.split('')) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA, character: ch);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump();
      expect(find.text('Nurse Clara Barton'), findsOneWidget);

      // The PIN from the keyboard too.
      for (final key in [
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.digit5,
        LogicalKeyboardKey.digit8,
        LogicalKeyboardKey.digit0,
      ]) {
        await tester.sendKeyEvent(key);
      }
      await tester.pump(const Duration(seconds: 1));
      expect(h.auth.user.value!.uid, 'nurse1');
      expect(
        find.text('Switch user'),
        findsNothing,
        reason: 'the sheet closes itself',
      );
      await tester.pump(const Duration(seconds: 4));
    });

    testWidgets('cancelling leaves the current user signed in', (tester) async {
      final h = await _harness();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showSwitchUserSheet(context),
                child: const Text('Switch'),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Switch'));
      await tester.pump();
      _fakeCameraSees!(h.nurseBadge.qrData);
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byTooltip('Cancel'));
      await tester.pump();
      expect(find.text('Switch user'), findsNothing);
      expect(h.auth.user.value!.uid, 'admin1');
      expect(h.ctrl.identity.value, isNull);
    });

    testWidgets('what the screen offers follows the person holding it', (
      tester,
    ) async {
      final h = await _harness();
      final doctorBadge = await h.mockAuth.issueBadge('doctor1');
      h.mockAuth.mockCredentials['doctor1'] = MockStaffCredential(pin: '3691');
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Authorized(
              permission: AppPermissions.prescribeMedication,
              child: Text('Prescribe'),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));

      await h.ctrl.onScanned(h.nurseBadge.qrData);
      await _typePinW(tester, h.ctrl, '2580');
      await tester.pump();
      expect(
        find.text('Prescribe'),
        findsNothing,
        reason: 'nurses do not prescribe',
      );

      await h.ctrl.onScanned(doctorBadge.qrData);
      await _typePinW(tester, h.ctrl, '3691');
      await tester.pump();
      expect(h.auth.user.value!.uid, 'doctor1');
      expect(find.text('Prescribe'), findsOneWidget);
    });
  });

  group('a pending screen arrangement', () {
    late _SpySurfaceLayoutStore spy;
    final real = SurfaceLayoutStore.instance;

    setUp(() {
      spy = _SpySurfaceLayoutStore();
      SurfaceLayoutStore.instance = spy;
    });

    tearDown(() => SurfaceLayoutStore.instance = real);

    test('is sent before the credentials go on sign-out', () async {
      final h = await _harness();
      spy.pending = true;

      await h.ctrl.signOut();

      expect(
        spy.flushes,
        1,
        reason:
            'a write left queued past sign-out would either be lost or '
            "land under the next clinician's token",
      );
    });

    test('is sent before a badge switch replaces the session', () async {
      final h = await _harness();
      await h.ctrl.onScanned(h.nurseBadge.qrData);
      spy.pending = true;

      await _typePin(h.ctrl, '2580');

      expect(spy.flushes, 1);
    });

    test('costs nothing when there is nothing queued', () async {
      // The guard exists because sign-out is racing a lock screen. If it ever
      // stops guarding, this passes and the one above fails — not both.
      final h = await _harness();
      spy.pending = false;

      await h.ctrl.signOut();

      expect(spy.flushes, 0);
    });
  });
}
