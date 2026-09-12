import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../../data/models/staff_credentials.dart';
import '../../../../data/services/device_settings.dart';
import '../../../widgets/attachment_section.dart';
import '../../patient/controllers/patient_session_registry.dart';
import '../controllers/auth_controller.dart';
import '../controllers/switch_user_controller.dart';

/// Builds the badge scanner: the camera by default, a fake in tests.
typedef BadgeScannerBuilder = Widget Function(
  BuildContext context,
  bool useFrontCamera,
  ValueChanged<String> onDetected,
);

/// Opens the switch-user panel over whatever is on screen, which stays put
/// underneath. Resolves to true when someone new is signed in.
Future<bool> showSwitchUserSheet(
  BuildContext context, {
  SwitchMode mode = SwitchMode.switchUser,
}) async {
  if (!Get.isRegistered<SwitchUserController>()) return false;
  SwitchUserController.to.reset();
  final switched = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'Switch user',
    barrierColor: Colors.black87,
    transitionDuration: Duration.zero,
    pageBuilder: (dialogContext, _, _) => SwitchUserPanel(
      mode: mode,
      // Signing in from the login screen also triggers a redirect; if that
      // already took the dialog down, there is nothing left to pop.
      onFinished: (ok) {
        if (dialogContext.mounted) Navigator.of(dialogContext).pop(ok);
      },
    ),
  );
  return switched ?? false;
}

const _bg = Color(0xFF0B1220);
const _surface = Color(0xFF111827);
const _border = Color(0xFF1F2937);
const _accent = Color(0xFF14B8A6);
const _muted = Color(0xFF94A3B8);
const _faint = Color(0xFF475569);
const _danger = Color(0xFFF87171);
const _warning = Color(0xFFFBBF24);

/// Scan badge -> confirm who it is -> PIN. Used for Switch User, the idle
/// lock and the login screen's badge option. See
/// `docs/shared-device-auth-design.md` §6.2.
class SwitchUserPanel extends StatefulWidget {
  final SwitchMode mode;

  /// Called with true after a successful switch, false on cancel.
  final ValueChanged<bool>? onFinished;

  final BadgeScannerBuilder? scannerBuilder;

  /// Replaces the camera wherever the panel appears. For tests.
  static BadgeScannerBuilder? debugScannerBuilder;

  const SwitchUserPanel({
    super.key,
    required this.mode,
    this.onFinished,
    this.scannerBuilder,
  });

  @override
  State<SwitchUserPanel> createState() => _SwitchUserPanelState();
}

class _SwitchUserPanelState extends State<SwitchUserPanel> {
  final SwitchUserController _ctrl = SwitchUserController.to;
  final FocusNode _keyFocus = FocusNode(debugLabel: 'switch-user-keys');
  final TextEditingController _badgeNoCtrl = TextEditingController();
  final TextEditingController _codeCtrl = TextEditingController();

  /// Keyboard-wedge barcode readers "type" the QR contents, then Enter.
  final StringBuffer _wedge = StringBuffer();
  final List<Worker> _workers = [];

  BadgeScannerBuilder? get _injectedScanner =>
      widget.scannerBuilder ?? SwitchUserPanel.debugScannerBuilder;

  bool get _cameraSupported =>
      _injectedScanner != null ||
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  @override
  void initState() {
    super.initState();
    if (!_cameraSupported) _ctrl.showManualEntry();
    _workers
      ..add(ever(_ctrl.stage, (SwitchStage s) {
        if (s == SwitchStage.pin || s == SwitchStage.scanning) _refocus();
      }))
      ..add(ever(_ctrl.completedSwitches, (_) => _onSwitched()));
    _refocus();
  }

  @override
  void dispose() {
    for (final w in _workers) {
      w.dispose();
    }
    _keyFocus.dispose();
    _badgeNoCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  void _refocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _keyFocus.requestFocus();
    });
  }

  void _onSwitched() {
    if (!mounted) return;
    final name = _ctrl.lastSwitchedTo.value?.name;
    if (name != null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text('Now signed in as $name'),
          duration: const Duration(seconds: 3),
        ),
      );
    }
    widget.onFinished?.call(true);
  }

  void _cancel() {
    _ctrl.reset();
    widget.onFinished?.call(false);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final isEnter =
        key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter;
    final canCancel = widget.mode != SwitchMode.locked;
    switch (_ctrl.stage.value) {
      case SwitchStage.pin:
        final ch = event.character;
        if (ch != null && RegExp(r'^[0-9]$').hasMatch(ch)) {
          _ctrl.addDigit(ch);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.backspace) {
          _ctrl.removeDigit();
          return KeyEventResult.handled;
        }
        if (isEnter) {
          unawaited(_ctrl.submitPin());
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.escape && canCancel) {
          _cancel();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      case SwitchStage.scanning:
        if (isEnter) {
          final raw = _wedge.toString();
          _wedge.clear();
          if (raw.isNotEmpty) unawaited(_ctrl.onScanned(raw));
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.escape && canCancel) {
          _cancel();
          return KeyEventResult.handled;
        }
        final ch = event.character;
        if (ch != null && ch.length == 1 && ch.codeUnitAt(0) >= 0x20) {
          _wedge.write(ch);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      default:
        return KeyEventResult.ignored;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _keyFocus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Material(
        color: _bg,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Obx(() {
                  final stage = _ctrl.stage.value;
                  final error = _ctrl.error.value;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _header(),
                      const SizedBox(height: 24),
                      switch (stage) {
                        SwitchStage.scanning => _scanning(),
                        SwitchStage.manualEntry => _manualEntry(),
                        SwitchStage.resolving => _busy('Checking badge…'),
                        SwitchStage.pin => _pinEntry(authenticating: false),
                        SwitchStage.authenticating => _pinEntry(authenticating: true),
                      },
                      if (error != null) ...[
                        const SizedBox(height: 16),
                        _errorBanner(error),
                      ],
                      const SizedBox(height: 20),
                      _footer(),
                    ],
                  );
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // --- sections ------------------------------------------------------------

  Widget _header() {
    final current = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>().user.value
        : null;
    final (IconData icon, String title, String subtitle) = switch (widget.mode) {
      SwitchMode.switchUser => (
          LucideIcons.repeat2,
          'Switch user',
          'Scan the badge of the person taking over. Everything open stays open.',
        ),
      SwitchMode.locked => (
          LucideIcons.lockKeyhole,
          'Device locked',
          current == null
              ? 'Scan a badge to continue.'
              : '${current.name} is signed in. Scan a badge to continue.',
        ),
      SwitchMode.signIn => (
          LucideIcons.idCard,
          'Sign in with your badge',
          'Scan your staff badge, then enter your PIN.',
        ),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: _accent.withValues(alpha: 0.15),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: _accent, size: 22),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(color: _muted, fontSize: 13, height: 1.4),
              ),
            ],
          ),
        ),
        if (widget.mode != SwitchMode.locked)
          IconButton(
            tooltip: 'Cancel',
            onPressed: _ctrl.isBusy ? null : _cancel,
            icon: const Icon(LucideIcons.x, color: _muted),
          ),
      ],
    );
  }

  Widget _scanning() {
    final settings =
        Get.isRegistered<DeviceSettings>() ? Get.find<DeviceSettings>() : null;
    final front = settings?.useFrontCamera.value ?? false;
    final builder = _injectedScanner ?? _defaultScanner;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Colors.black),
                builder(context, front, (raw) => unawaited(_ctrl.onScanned(raw))),
                const IgnorePointer(child: CustomPaint(painter: _FramePainter())),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Hold your staff badge up to the camera',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontSize: 15),
        ),
        const SizedBox(height: 4),
        const Text(
          'A barcode reader works too.',
          textAlign: TextAlign.center,
          style: TextStyle(color: _muted, fontSize: 12),
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: _ctrl.showManualEntry,
              icon: const Icon(LucideIcons.keyboard, size: 18),
              label: const Text('Type badge code'),
              style: TextButton.styleFrom(foregroundColor: _accent),
            ),
            if (settings != null && _injectedScanner == null)
              TextButton.icon(
                onPressed: () => settings.setUseFrontCamera(!front),
                icon: const Icon(LucideIcons.rotateCcw, size: 18),
                label: Text(front ? 'Use back camera' : 'Use front camera'),
                style: TextButton.styleFrom(foregroundColor: _muted),
              ),
          ],
        ),
      ],
    );
  }

  static Widget _defaultScanner(
    BuildContext context,
    bool useFrontCamera,
    ValueChanged<String> onDetected,
  ) =>
      _CameraScanner(
        key: ValueKey(useFrontCamera),
        useFrontCamera: useFrontCamera,
        onDetected: onDetected,
      );

  Widget _manualEntry() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_cameraSupported)
          const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: Text(
              'This device has no camera for badges. Type the number and backup '
              'code printed on the badge.',
              style: TextStyle(color: _muted, fontSize: 13, height: 1.4),
            ),
          ),
        _darkField(
          controller: _badgeNoCtrl,
          label: 'Badge number',
          hint: 'B-0427',
          autofocus: true,
        ),
        const SizedBox(height: 12),
        _darkField(
          controller: _codeCtrl,
          label: 'Backup code',
          hint: 'ABCD-2345',
          characters: true,
          onSubmitted: (_) => _submitManual(),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _submitManual,
          style: FilledButton.styleFrom(
            backgroundColor: _accent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          child: const Text('Continue'),
        ),
        if (_cameraSupported)
          TextButton.icon(
            onPressed: _ctrl.showScanner,
            icon: const Icon(LucideIcons.camera, size: 18),
            label: const Text('Use the camera instead'),
            style: TextButton.styleFrom(foregroundColor: _muted),
          ),
      ],
    );
  }

  void _submitManual() =>
      unawaited(_ctrl.submitManual(_badgeNoCtrl.text, _codeCtrl.text));

  Widget _darkField({
    required TextEditingController controller,
    required String label,
    required String hint,
    bool autofocus = false,
    bool characters = false,
    ValueChanged<String>? onSubmitted,
  }) {
    OutlineInputBorder border(Color c) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: c),
        );
    return TextField(
      controller: controller,
      autofocus: autofocus,
      autocorrect: false,
      enableSuggestions: false,
      textCapitalization:
          characters ? TextCapitalization.characters : TextCapitalization.none,
      onSubmitted: onSubmitted,
      style: const TextStyle(color: Colors.white, fontSize: 16, letterSpacing: 1.2),
      cursorColor: _accent,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        filled: true,
        fillColor: _surface,
        labelStyle: const TextStyle(color: _muted),
        hintStyle: const TextStyle(color: _faint),
        border: border(_border),
        enabledBorder: border(_border),
        focusedBorder: border(_accent),
      ),
    );
  }

  Widget _busy(String label) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 48),
        child: Column(
          children: [
            const CircularProgressIndicator(color: _accent),
            const SizedBox(height: 16),
            Text(label, style: const TextStyle(color: _muted)),
          ],
        ),
      );

  Widget _pinEntry({required bool authenticating}) {
    final who = _ctrl.identity.value;
    if (who == null) return _busy('Checking badge…');
    final auth = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    final notice = auth == null ? null : _draftNotice(who, auth);
    final entered = _ctrl.pin.value.length;
    final slots = who.pinLength ?? PinPolicy.maxLength;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _identityCard(who, auth),
        if (notice != null) ...[const SizedBox(height: 12), notice],
        const SizedBox(height: 24),
        Text(
          _ctrl.isSameUser ? 'Welcome back. Enter your PIN' : 'Enter your PIN',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 24,
          child: authenticating
              ? const Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: _accent),
                  ),
                )
              : _PinDots(
                  slots: slots,
                  filled: entered,
                  shakeKey: _ctrl.rejections.value,
                ),
        ),
        const SizedBox(height: 24),
        _keypad(enabled: !authenticating),
        if (who.pinLength == null) ...[
          const SizedBox(height: 12),
          FilledButton(
            onPressed: !authenticating && entered >= PinPolicy.minLength
                ? () => unawaited(_ctrl.submitPin())
                : null,
            style: FilledButton.styleFrom(backgroundColor: _accent),
            child: const Text('Continue'),
          ),
        ],
        const SizedBox(height: 8),
        TextButton(
          onPressed: authenticating ? null : _ctrl.showScanner,
          style: TextButton.styleFrom(foregroundColor: _muted),
          child: const Text('Not you? Scan another badge'),
        ),
      ],
    );
  }

  Widget _identityCard(BadgeIdentity who, AuthController? auth) {
    final photo = who.photoUrl;
    // Profile photos are private storage objects; without a session there is
    // nothing to fetch them with, so the login screen shows initials.
    final canShowPhoto =
        photo != null && photo.isNotEmpty && auth?.user.value != null;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border),
      ),
      child: Row(
        children: [
          canShowPhoto
              ? ClipOval(
                  child: AppAttachmentImage(url: photo, width: 56, height: 56),
                )
              : CircleAvatar(
                  radius: 28,
                  backgroundColor: _accent.withValues(alpha: 0.2),
                  child: Text(
                    who.initials,
                    style: const TextStyle(
                      color: _accent,
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  ),
                ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  who.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(who.displayRole, style: const TextStyle(color: _muted, fontSize: 13)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(LucideIcons.idCard, size: 13, color: _faint),
                    const SizedBox(width: 4),
                    Text(who.badgeNo, style: const TextStyle(color: _faint, fontSize: 12)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Warns the incoming person that the outgoing one left unsaved input on
  /// the open chart, which will be signed by whoever saves it.
  Widget? _draftNotice(BadgeIdentity who, AuthController auth) {
    final current = auth.user.value;
    if (current == null || current.uid == who.userId) return null;
    if (!Get.isRegistered<PatientSessionRegistry>()) return null;
    final registry = Get.find<PatientSessionRegistry>();
    final patientId = registry.currentPatientId.value;
    if (patientId == null || !registry.hasUnsavedDrafts(patientId)) return null;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _warning.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(LucideIcons.shieldAlert, size: 18, color: _warning),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${current.name} has unsaved changes on this chart. If you save '
              'them, they will be recorded under your name.',
              style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 13, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _keypad({required bool enabled}) {
    Widget key(String label, {VoidCallback? onTap, IconData? icon, String? semantics}) =>
        _KeypadButton(
          label: label,
          icon: icon,
          semanticsLabel: semantics,
          onTap: enabled ? onTap : null,
        );
    Widget row(List<Widget> keys) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: keys),
        );
    return Column(
      children: [
        for (final digits in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          row([for (final d in digits) key(d, onTap: () => _ctrl.addDigit(d))]),
        row([
          key('Clear', onTap: _ctrl.clearPin, semantics: 'Clear PIN'),
          key('0', onTap: () => _ctrl.addDigit('0')),
          key(
            '',
            icon: LucideIcons.delete,
            onTap: _ctrl.removeDigit,
            semantics: 'Delete last digit',
          ),
        ]),
      ],
    );
  }

  Widget _errorBanner(String message) => Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: _danger.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _danger.withValues(alpha: 0.4)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(LucideIcons.shieldAlert, size: 18, color: _danger),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(color: Color(0xFFFECACA), fontSize: 13, height: 1.4),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _footer() {
    final device = Get.isRegistered<DeviceSettings>()
        ? Get.find<DeviceSettings>().deviceId.value
        : '';
    return Column(
      children: [
        if (widget.mode == SwitchMode.locked)
          TextButton.icon(
            onPressed: _ctrl.isBusy ? null : () => unawaited(_ctrl.signOut()),
            icon: const Icon(LucideIcons.logOut, size: 16),
            label: const Text('Sign out instead'),
            style: TextButton.styleFrom(foregroundColor: _muted),
          ),
        if (device.isNotEmpty)
          Text(
            'This device: $device',
            textAlign: TextAlign.center,
            style: const TextStyle(color: _faint, fontSize: 11),
          ),
      ],
    );
  }
}

class _KeypadButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final String? semanticsLabel;
  final VoidCallback? onTap;

  const _KeypadButton({
    required this.label,
    this.icon,
    this.semanticsLabel,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isWord = label.length > 1;
    return Semantics(
      button: true,
      label: semanticsLabel ?? label,
      excludeSemantics: true,
      child: SizedBox(
        width: 72,
        height: 72,
        child: Material(
          color: _surface,
          shape: const CircleBorder(side: BorderSide(color: _border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Center(
              child: icon != null
                  ? Icon(icon, color: onTap == null ? _faint : _muted, size: 22)
                  : Text(
                      label,
                      style: TextStyle(
                        color: onTap == null ? _faint : (isWord ? _muted : Colors.white),
                        fontSize: isWord ? 13 : 26,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PinDots extends StatelessWidget {
  final int slots;
  final int filled;

  /// Changes on every refused PIN, restarting the shake.
  final int shakeKey;

  const _PinDots({required this.slots, required this.filled, required this.shakeKey});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      key: ValueKey(shakeKey),
      tween: Tween(begin: shakeKey == 0 ? 0 : 1, end: 0),
      duration: const Duration(milliseconds: 450),
      builder: (context, t, child) => Transform.translate(
        offset: Offset(math.sin(t * math.pi * 6) * 12 * t, 0),
        child: child,
      ),
      child: Semantics(
        label: '$filled of $slots digits entered',
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < slots; i++)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 8),
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < filled ? _accent : Colors.transparent,
                  border: Border.all(color: i < filled ? _accent : _faint, width: 2),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CameraScanner extends StatefulWidget {
  final bool useFrontCamera;
  final ValueChanged<String> onDetected;

  const _CameraScanner({
    super.key,
    required this.useFrontCamera,
    required this.onDetected,
  });

  @override
  State<_CameraScanner> createState() => _CameraScannerState();
}

class _CameraScannerState extends State<_CameraScanner> {
  late final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    facing: widget.useFrontCamera ? CameraFacing.front : CameraFacing.back,
    detectionSpeed: DetectionSpeed.noDuplicates,
  );

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MobileScanner(
      controller: _controller,
      onDetect: (capture) {
        for (final barcode in capture.barcodes) {
          final value = barcode.rawValue;
          if (value != null && value.isNotEmpty) {
            widget.onDetected(value);
            return;
          }
        }
      },
      errorBuilder: (context, error) {
        final denied = error.errorCode == MobileScannerErrorCode.permissionDenied;
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(LucideIcons.cameraOff, color: _muted, size: 36),
                const SizedBox(height: 12),
                Text(
                  denied
                      ? 'Camera access is off. Allow it in the device settings, '
                          'or type the badge code instead.'
                      : 'The camera is unavailable. Type the badge code instead.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _muted, fontSize: 13, height: 1.4),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Corner brackets framing where the badge should go.
class _FramePainter extends CustomPainter {
  const _FramePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = _accent
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final inset = size.shortestSide * 0.18;
    final arm = size.shortestSide * 0.12;
    final r = Rect.fromLTRB(inset, inset, size.width - inset, size.height - inset);
    for (final (corner, dx, dy) in [
      (r.topLeft, 1.0, 1.0),
      (r.topRight, -1.0, 1.0),
      (r.bottomLeft, 1.0, -1.0),
      (r.bottomRight, -1.0, -1.0),
    ]) {
      canvas
        ..drawLine(corner, corner.translate(arm * dx, 0), paint)
        ..drawLine(corner, corner.translate(0, arm * dy), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
