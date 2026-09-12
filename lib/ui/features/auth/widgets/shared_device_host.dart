import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../app/routes/app_router.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../controllers/auth_controller.dart';
import '../controllers/switch_user_controller.dart';
import 'change_pin_dialog.dart';
import 'switch_user_panel.dart';

/// Wraps the router's Navigator (GetMaterialApp.router's `builder`), which is
/// the only place that sits above every route and dialog. From there:
///
///  * every tap and key press counts as activity, including inside dialogs,
///    so nobody is locked out halfway through a long form;
///  * the idle lock covers open dialogs too, not just the page beneath;
///  * a temporary PIN is replaced before the person carries on.
///
/// See `docs/shared-device-auth-design.md` §6.5.
class SharedDeviceHost extends StatefulWidget {
  final Widget child;

  /// Where the change-PIN prompt opens. Defaults to the router's navigator.
  final GlobalKey<NavigatorState>? navigatorKey;

  const SharedDeviceHost({super.key, required this.child, this.navigatorKey});

  @override
  State<SharedDeviceHost> createState() => _SharedDeviceHostState();
}

class _SharedDeviceHostState extends State<SharedDeviceHost> {
  final List<Worker> _workers = [];
  String? _checkedUid;
  bool _prompting = false;

  SwitchUserController? get _ctrl => Get.isRegistered<SwitchUserController>()
      ? SwitchUserController.to
      : null;

  @override
  void initState() {
    super.initState();
    final ctrl = _ctrl;
    if (ctrl != null) {
      _workers.add(ever(ctrl.pendingPinChange, (bool pending) {
        if (pending) unawaited(_promptPinChange());
      }));
    }
    if (Get.isRegistered<AuthController>()) {
      final auth = Get.find<AuthController>();
      _workers.add(ever(auth.user, (UserProfile? u) => unawaited(_checkTemporaryPin(u))));
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_checkTemporaryPin(auth.user.value)),
      );
    }
  }

  @override
  void dispose() {
    for (final w in _workers) {
      w.dispose();
    }
    super.dispose();
  }

  /// A password sign-in after an administrator reset the PIN must also end
  /// in choosing a new one, not only a badge sign-in.
  Future<void> _checkTemporaryPin(UserProfile? user) async {
    if (user == null) {
      _checkedUid = null;
      return;
    }
    // The profile is republished on every token refresh; check once per person.
    if (user.uid == _checkedUid) return;
    _checkedUid = user.uid;
    if (!Get.isRegistered<AuthRepository>()) return;
    try {
      final status = await Get.find<AuthRepository>().getMyCredentialStatus();
      if (status.mustChangePin) await _promptPinChange();
    } catch (_) {
      // Badges are optional; a failed check must never get in the way of work.
    }
  }

  Future<void> _promptPinChange() async {
    _ctrl?.pendingPinChange.value = false;
    if (_prompting || !mounted) return;
    final navContext =
        (widget.navigatorKey ?? AppRouter.rootNavigatorKey).currentContext;
    if (navContext == null) return;
    _prompting = true;
    try {
      await ChangePinDialog.show(navContext, mustChange: true);
    } finally {
      _prompting = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _ctrl;
    if (ctrl == null) return widget.child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => ctrl.registerActivity(),
      child: Obx(
        () => Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            if (ctrl.isLocked.value) const Positioned.fill(child: _LockLayer()),
          ],
        ),
      ),
    );
  }
}

/// Opaque to touches and to screen readers, so nothing underneath can be
/// read or operated while locked. Hosts its own Navigator because this layer
/// is above the app's: text fields need an Overlay to edit in.
class _LockLayer extends StatelessWidget {
  const _LockLayer();

  @override
  Widget build(BuildContext context) {
    return BlockSemantics(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        // The app's HeroController belongs to the app's Navigator; sharing it
        // with this one is an assertion failure.
        child: HeroControllerScope.none(
          child: Navigator(
            onGenerateRoute: (settings) => PageRouteBuilder<void>(
              settings: settings,
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              pageBuilder: (_, _, _) =>
                  const SwitchUserPanel(mode: SwitchMode.locked),
            ),
          ),
        ),
      ),
    );
  }
}

/// The system back button, made to do nothing while the device is locked.
///
/// The lock sits above the router, so without this Android's back button
/// still reached the router and could pop the page underneath: still hidden,
/// but not the page that was open when the lock came down.
class LockAwareBackButtonDispatcher extends RootBackButtonDispatcher {
  final bool Function() isLocked;

  LockAwareBackButtonDispatcher({required this.isLocked});

  @override
  Future<bool> didPopRoute() {
    if (isLocked()) return SynchronousFuture<bool>(true); // handled: ignored
    return super.didPopRoute();
  }
}

/// The app's back-button dispatcher, handed to GetMaterialApp.router.
final LockAwareBackButtonDispatcher appBackButtonDispatcher =
    LockAwareBackButtonDispatcher(
  isLocked: () =>
      Get.isRegistered<SwitchUserController>() &&
      SwitchUserController.to.isLocked.value,
);

