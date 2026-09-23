import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../../../data/models/staff_credentials.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/services/badge_auth_client.dart';
import '../../../../data/services/device_settings.dart';
import '../../patient/controllers/draft_persistence.dart';
import '../../workspace/widget_surface/controllers/surface_layout_store.dart';
import 'auth_controller.dart';

/// Where the switch-user flow is.
enum SwitchStage { scanning, manualEntry, resolving, pin, authenticating }

/// Why the badge panel is on screen.
enum SwitchMode {
  /// Someone tapped Switch User. Cancelling keeps the current user.
  switchUser,

  /// The device locked itself after being idle. There is no cancel.
  locked,

  /// Nobody is signed in: the login screen's badge option.
  signIn,
}

/// Hands a shared device from one member of staff to the next without
/// closing anything: scan badge -> confirm identity -> PIN -> the new person
/// is the signed-in user, with every open chart still open.
///
/// Also owns the idle lock on devices marked as shared. See
/// `docs/shared-device-auth-design.md` §5, §6.3 and §6.5.
class SwitchUserController extends GetxController {
  final BadgeAuthClient _client;
  final AuthController _auth;
  final DeviceSettings _settings;

  SwitchUserController({
    BadgeAuthClient? client,
    AuthController? auth,
    DeviceSettings? settings,
  })  : _client = client ?? Get.find<BadgeAuthClient>(),
        _auth = auth ?? Get.find<AuthController>(),
        _settings = settings ?? Get.find<DeviceSettings>();

  static SwitchUserController get to => Get.find<SwitchUserController>();

  final Rx<SwitchStage> stage = SwitchStage.scanning.obs;

  /// Whose badge was scanned, once the server has said.
  final Rxn<BadgeIdentity> identity = Rxn<BadgeIdentity>();

  final RxnString error = RxnString();

  /// Digits typed so far. Never leaves this controller except to the server.
  final RxString pin = ''.obs;

  /// Bumped on every refused PIN, so the PIN dots can shake.
  final RxInt rejections = 0.obs;

  /// The idle lock is showing.
  final RxBool isLocked = false.obs;

  /// The last sign-in used an administrator's temporary PIN; the UI should
  /// ask for a new one.
  final RxBool pendingPinChange = false.obs;

  /// Who the device was last handed to, and a counter the panels watch to
  /// know a switch completed (the PIN auto-submits, so no button press
  /// returns the result).
  final Rxn<UserProfile> lastSwitchedTo = Rxn<UserProfile>();
  final RxInt completedSwitches = 0.obs;

  BadgeCredential? _credential;
  Timer? _softLockTimer;
  Timer? _hardSignOutTimer;
  final List<Worker> _workers = [];

  bool get isBusy =>
      stage.value == SwitchStage.resolving ||
      stage.value == SwitchStage.authenticating;

  String get deviceId => _settings.deviceId.value;

  /// The scanned badge belongs to whoever is already signed in: unlocking,
  /// not switching.
  bool get isSameUser =>
      identity.value != null && identity.value!.userId == _auth.user.value?.uid;

  @visibleForTesting
  bool get softLockArmed => _softLockTimer?.isActive ?? false;

  @visibleForTesting
  bool get hardSignOutArmed => _hardSignOutTimer?.isActive ?? false;

  @override
  void onInit() {
    super.onInit();
    _workers
      ..add(ever(_auth.user, (_) => _onUserChanged()))
      ..add(ever(_settings.sharedDeviceMode, (_) => restartIdleTimers()))
      ..add(ever(_settings.softLockMinutes, (_) => restartIdleTimers()))
      ..add(ever(_settings.hardSignOutMinutes, (_) => restartIdleTimers()));
    HardwareKeyboard.instance.addHandler(_onKey);
    restartIdleTimers();
  }

  @override
  void onClose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    for (final w in _workers) {
      w.dispose();
    }
    _cancelIdleTimers();
    super.onClose();
  }

  // --- the flow --------------------------------------------------------

  void reset({SwitchStage to = SwitchStage.scanning}) {
    stage.value = to;
    identity.value = null;
    error.value = null;
    pin.value = '';
    _credential = null;
  }

  void showManualEntry() {
    if (!isBusy) reset(to: SwitchStage.manualEntry);
  }

  void showScanner() {
    if (!isBusy) reset();
  }

  /// Handles what a camera or keyboard-wedge reader delivered.
  Future<void> onScanned(String raw) async {
    if (stage.value != SwitchStage.scanning &&
        stage.value != SwitchStage.manualEntry) {
      return;
    }
    final credential = BadgeCredential.tryParseScan(raw);
    if (credential == null) {
      error.value = 'That code is not a staff badge.';
      return;
    }
    await submitCredential(credential);
  }

  /// The badge number and backup code, typed from the card.
  Future<void> submitManual(String badgeNo, String code) async {
    final credential = ManualBadgeCredential.tryParse(badgeNo, code);
    if (credential == null) {
      error.value = 'Check the badge number and the 8-character backup code '
          'printed on the badge.';
      return;
    }
    await submitCredential(credential);
  }

  Future<void> submitCredential(BadgeCredential credential) async {
    if (isBusy) return;
    final back = stage.value == SwitchStage.manualEntry
        ? SwitchStage.manualEntry
        : SwitchStage.scanning;
    stage.value = SwitchStage.resolving;
    error.value = null;
    try {
      final who = await _client.resolve(credential, deviceId: deviceId);
      if (!who.hasPin) {
        throw const BadgeAuthException(BadgeAuthFailure.pinNotSet);
      }
      if (who.isLocked) {
        throw BadgeAuthException(
          BadgeAuthFailure.locked,
          lockedUntil: who.lockedUntil,
        );
      }
      _credential = credential;
      identity.value = who;
      pin.value = '';
      stage.value = SwitchStage.pin;
    } on BadgeAuthException catch (e) {
      error.value = e.message;
      stage.value = back;
    } catch (_) {
      error.value = const BadgeAuthException(BadgeAuthFailure.unknown).message;
      stage.value = back;
    }
  }

  void addDigit(String digit) {
    if (stage.value != SwitchStage.pin) return;
    if (pin.value.length >= PinPolicy.maxLength) return;
    pin.value += digit;
    // The server said how long this person's PIN is, so there is no
    // "Continue" to press: the last digit submits.
    final expected = identity.value?.pinLength;
    if (expected != null && pin.value.length == expected) {
      unawaited(submitPin());
    }
  }

  void removeDigit() {
    if (stage.value != SwitchStage.pin || pin.value.isEmpty) return;
    pin.value = pin.value.substring(0, pin.value.length - 1);
  }

  void clearPin() {
    if (stage.value == SwitchStage.pin) pin.value = '';
  }

  /// Exchanges badge + PIN for a session and adopts it in place. Returns the
  /// new user, or null if it was refused.
  Future<UserProfile?> submitPin() async {
    final credential = _credential;
    if (stage.value != SwitchStage.pin || credential == null) return null;
    if (pin.value.length < PinPolicy.minLength) {
      error.value = 'Enter your PIN.';
      return null;
    }
    stage.value = SwitchStage.authenticating;
    error.value = null;
    try {
      final session = await _client.authenticate(
        credential,
        pin.value,
        deviceId: deviceId,
        previousAccessToken: _auth.currentAccessToken,
      );
      // A badge switch replaces the session outright, so the outgoing
      // clinician's pending layout write has to go now or not at all. Guarded
      // for the same reason as in signOut: the switch is what the person at the
      // tablet is waiting for.
      if (SurfaceLayoutStore.instance.hasPendingWrites) {
        await SurfaceLayoutStore.instance.flush();
      }
      final profile = await _auth.adoptBadgeSession(session);
      isLocked.value = false;
      pendingPinChange.value = session.mustChangePin;
      reset();
      restartIdleTimers();
      lastSwitchedTo.value = profile;
      completedSwitches.value++;
      return profile;
    } on BadgeAuthException catch (e) {
      _refuse(e.message, keepIdentity: e.failure == BadgeAuthFailure.pinIncorrect);
      return null;
    } catch (e) {
      _refuse(
        'Could not switch user: ${e.toString().replaceAll('Exception: ', '')}',
        keepIdentity: false,
      );
      return null;
    }
  }

  void _refuse(String message, {required bool keepIdentity}) {
    pin.value = '';
    rejections.value++;
    error.value = message;
    if (keepIdentity) {
      stage.value = SwitchStage.pin;
    } else {
      // Locked, revoked or disabled: this badge is done; let the next person
      // scan theirs.
      _credential = null;
      identity.value = null;
      stage.value = SwitchStage.scanning;
    }
  }

  // --- idle lock -------------------------------------------------------

  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent) registerActivity();
    return false; // observe only; never consume
  }

  void _onUserChanged() {
    if (_auth.user.value == null) {
      isLocked.value = false;
      reset();
      // A draft is clinical text about a named patient, and on a shared device
      // it would otherwise sit on disk for whoever signs in next.
      unawaited(DraftPersistence.instance.clearAll());
    }
    restartIdleTimers();
  }

  /// Pointer and key activity. Ignored while locked: tapping at the lock
  /// screen must not keep the session alive indefinitely.
  void registerActivity() {
    if (!isLocked.value) restartIdleTimers();
  }

  void restartIdleTimers() {
    // Under the lock only the hard sign-out clock runs, and it keeps
    // counting from the last real activity.
    if (isLocked.value) return;
    _cancelIdleTimers();
    if (!_settings.sharedDeviceMode.value || _auth.user.value == null) return;
    final soft = _settings.softLockMinutes.value;
    if (soft > 0) {
      _softLockTimer = Timer(Duration(minutes: soft), lockNow);
    }
    _hardSignOutTimer = Timer(
      Duration(minutes: _settings.hardSignOutMinutes.value),
      () => unawaited(signOut()),
    );
  }

  /// Covers the screen until a badge and PIN are presented. The session,
  /// streams and open charts all stay as they are underneath.
  void lockNow() {
    if (_auth.user.value == null || isLocked.value) return;
    _softLockTimer?.cancel();
    reset();
    isLocked.value = true;
  }

  /// The one path that still ends in the login screen.
  Future<void> signOut() async {
    _cancelIdleTimers();
    isLocked.value = false;
    reset();
    // Before the credentials go, not after: a sign-out that failed partway
    // must not leave one clinician's unsaved notes for the next to find.
    await DraftPersistence.instance.clearAll();
    // Same reasoning, opposite direction: a pending layout write has to land
    // under its own author's token, so it is sent before the session ends
    // rather than dropped. The cache itself is cleared by SurfaceLayoutPrimer,
    // which watches the user.
    //
    // Guarded rather than awaited unconditionally: a hard idle sign-out is
    // racing a lock screen, and there is no reason to spend a turn of the event
    // loop on a flush with nothing in it.
    if (SurfaceLayoutStore.instance.hasPendingWrites) {
      await SurfaceLayoutStore.instance.flush();
    }
    await _auth.logout();
  }

  void _cancelIdleTimers() {
    _softLockTimer?.cancel();
    _hardSignOutTimer?.cancel();
    _softLockTimer = null;
    _hardSignOutTimer = null;
  }
}
