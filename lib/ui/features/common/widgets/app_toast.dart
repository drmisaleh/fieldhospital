import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Severity level of an alert toast.
enum ToastType {
  error,
  warning,
  success,
  info,
}

/// An individual toast notification data model.
class ToastItem {
  final String id;
  final String title;
  final String message;
  final ToastType type;
  final Duration? duration;
  final String? actionLabel;
  final VoidCallback? onAction;
  final DateTime timestamp;

  ToastItem({
    required this.id,
    required this.title,
    required this.message,
    required this.type,
    this.duration,
    this.actionLabel,
    this.onAction,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  /// Whether this alert is persistent (does not auto-dismiss).
  bool get isPersistent => duration == null;
}

/// Global controller and entry-point for clinical toasts.
class AppToast {
  static final RxList<ToastItem> toasts = <ToastItem>[].obs;
  static int _counter = 0;
  static const int _maxVisibleToasts = 5;
  static OverlayEntry? _fallbackOverlayEntry;

  static void _ensureMounted() {
    if (ToastHost.hasActiveHost) return;
    if (_fallbackOverlayEntry != null && _fallbackOverlayEntry!.mounted) return;

    final overlayState = Get.key.currentState?.overlay ??
        (Get.overlayContext != null ? Overlay.maybeOf(Get.overlayContext!) : null);

    if (overlayState != null) {
      _fallbackOverlayEntry = OverlayEntry(
        builder: (context) => const ToastHost(child: SizedBox.shrink()),
      );
      overlayState.insert(_fallbackOverlayEntry!);
    }
  }

  /// Shows an Error toast. By default does NOT auto-dismiss (`duration = null`)
  /// so clinicians never miss critical failures.
  static void error(
    String title,
    String message, {
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    show(
      title: title,
      message: message,
      type: ToastType.error,
      duration: duration, // Defaults to null (persistent)
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  /// Shows a Warning toast. By default does NOT auto-dismiss (`duration = null`)
  /// so clinical warnings and precautions stay visible until acknowledged.
  static void warning(
    String title,
    String message, {
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    show(
      title: title,
      message: message,
      type: ToastType.warning,
      duration: duration, // Defaults to null (persistent)
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  /// Shows a Success toast. Defaults to auto-dismissing after 4 seconds.
  static void success(
    String title,
    String message, {
    Duration? duration = const Duration(seconds: 4),
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    show(
      title: title,
      message: message,
      type: ToastType.success,
      duration: duration,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  /// Shows an Info toast. Defaults to auto-dismissing after 4 seconds.
  static void info(
    String title,
    String message, {
    Duration? duration = const Duration(seconds: 4),
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    show(
      title: title,
      message: message,
      type: ToastType.info,
      duration: duration,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  /// Base method to show a toast.
  static void show({
    required String title,
    required String message,
    ToastType type = ToastType.info,
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    // If not specified, errors and warnings are persistent (duration: null),
    // while success and info auto-dismiss after 4 seconds.
    final effectiveDuration = duration ??
        ((type == ToastType.error || type == ToastType.warning)
            ? null
            : const Duration(seconds: 4));

    final id = 'toast_${DateTime.now().millisecondsSinceEpoch}_${++_counter}';

    final item = ToastItem(
      id: id,
      title: title,
      message: plainErrorText(message),
      type: type,
      duration: effectiveDuration,
      actionLabel: actionLabel,
      onAction: onAction,
    );

    // Limit visible toasts queue
    if (toasts.length >= _maxVisibleToasts) {
      final oldest = toasts.first;
      dismiss(oldest.id);
    }

    toasts.add(item);
    _ensureMounted();

    // Register lifecycle cleaner with GetX if available so tests calling Get.reset() clear toasts
    try {
      if (!Get.isRegistered<_ToastLifecycleController>()) {
        Get.put<_ToastLifecycleController>(_ToastLifecycleController(), permanent: false);
      }
    } catch (_) {}
  }

  /// Dismisses a toast by its unique [id].
  static void dismiss(String id) {
    toasts.removeWhere((t) => t.id == id);
    if (toasts.isEmpty && _fallbackOverlayEntry != null) {
      try {
        _fallbackOverlayEntry?.remove();
      } catch (_) {}
      _fallbackOverlayEntry = null;
    }
  }

  /// Clears all active toasts.
  static void clearAll() {
    toasts.clear();
    if (_fallbackOverlayEntry != null) {
      try {
        _fallbackOverlayEntry?.remove();
      } catch (_) {}
      _fallbackOverlayEntry = null;
    }
  }

  /// Compatible drop-in adapter for Get.snackbar calls.
  /// Automatically classifies alert severity (Error, Warning, Success, Info)
  /// and applies top-right docking and non-autodismissing safety for warnings/errors.
  static void snackbar(
    String title,
    String message, {
    Color? colorText,
    Duration? duration,
    bool instantInit = true,
    SnackPosition? snackPosition,
    Widget? titleText,
    Widget? messageText,
    Widget? icon,
    bool? shouldIconPulse,
    double? maxWidth,
    EdgeInsets? margin,
    EdgeInsets? padding,
    double? borderRadius,
    Color? borderColor,
    double? borderWidth,
    Color? backgroundColor,
    Color? leftBarIndicatorColor,
    List<BoxShadow>? boxShadows,
    Gradient? backgroundGradient,
    TextButton? mainButton,
    OnTap? onTap,
    bool? isDismissible,
    bool? showProgressIndicator,
    DismissDirection? dismissDirection,
    AnimationController? progressIndicatorController,
    Color? progressIndicatorBackgroundColor,
    Animation<Color>? progressIndicatorValueColor,
    SnackStyle? snackStyle,
    Curve? forwardAnimationCurve,
    Curve? reverseAnimationCurve,
    Duration? animationDuration,
    double? barBlur,
    double? overlayBlur,
    SnackbarStatusCallback? snackbarStatus,
    Color? overlayColor,
    Form? userInputForm,
    ToastType? type,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final lowerTitle = title.toLowerCase();

    // A caller that coloured its snackbar said what it meant: red for a
    // refusal, green for done. That used to be ignored and the kind guessed
    // from the words, so "Role Deleted", styled red, showed as info.
    ToastType resolvedType =
        type ?? _typeFromHue(backgroundColor ?? leftBarIndicatorColor) ?? ToastType.info;
    if (type == null && (backgroundColor ?? leftBarIndicatorColor) == null) {
      if (lowerTitle.contains('fail') ||
          lowerTitle.contains('error') ||
          lowerTitle.contains('denied') ||
          lowerTitle.contains('invalid') ||
          lowerTitle.contains('cannot') ||
          RegExp(r'\bnot\b').hasMatch(lowerTitle) ||
          lowerTitle.contains('exception') ||
          lowerTitle.contains('rejected') ||
          lowerTitle.contains('blocked')) {
        resolvedType = ToastType.error;
      } else if (lowerTitle.contains('warn') ||
          lowerTitle.contains('caution') ||
          lowerTitle.contains('alert') ||
          lowerTitle.contains('unavailable') ||
          lowerTitle.contains('missing') ||
          lowerTitle.contains('required') ||
          lowerTitle.contains('conflict')) {
        // The title only. "must" or "required" anywhere in the message used
        // to turn a success into a warning that never went away.
        resolvedType = ToastType.warning;
      } else if (lowerTitle.contains('success') ||
          lowerTitle.contains('saved') ||
          lowerTitle.contains('copied') ||
          lowerTitle.contains('updated') ||
          lowerTitle.contains('created') ||
          lowerTitle.contains('admitted') ||
          lowerTitle.contains('discharged') ||
          lowerTitle.contains('complete') ||
          lowerTitle.contains('verified') ||
          lowerTitle.contains('added') ||
          lowerTitle.contains('started') ||
          lowerTitle.contains('placed') ||
          lowerTitle.contains('deleted') ||
          lowerTitle.contains('removed') ||
          lowerTitle.contains('recorded') ||
          lowerTitle.contains('signed') ||
          lowerTitle.contains('registered') ||
          lowerTitle.contains('released') ||
          lowerTitle.contains('dispensed') ||
          lowerTitle.contains('issued') ||
          lowerTitle.contains('archived') ||
          lowerTitle.contains('restored') ||
          lowerTitle.contains('moved') ||
          lowerTitle.contains('sent')) {
        resolvedType = ToastType.success;
      }
    }

    show(
      title: title,
      message: message,
      type: resolvedType,
      duration: duration,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }
}

/// The kind a snackbar's colour says: red an error, amber a warning, green a
/// success, blue info. Null for no colour, or a grey that says nothing.
ToastType? _typeFromHue(Color? color) {
  if (color == null) return null;
  final hsv = HSVColor.fromColor(color);
  if (hsv.saturation < 0.25) return null;
  final h = hsv.hue;
  if (h < 20 || h >= 330) return ToastType.error;
  if (h < 60) return ToastType.warning;
  if (h < 170) return ToastType.success;
  return ToastType.info;
}

/// What went wrong, said plainly: for a toast or a form's error line.
///
/// Screens wrote `'Failed to save: $e'`, which put a Postgrest or Dart
/// exception's text in front of a clinician - "PostgrestException(message:
/// new row violates row-level security policy ..., code: 42501, ...)" - with
/// nothing about what to do. Use this for new messages; [AppToast] also runs
/// every message through [plainErrorText], so the old ones read better too.
String describeError(Object error) => plainErrorText(error.toString());

/// [message] with any raw exception text in it made plain. Text that is not
/// an exception passes through unchanged.
String plainErrorText(String message) {
  var m = message;
  final lower = m.toLowerCase();
  // Where it failed is the same whatever the wording: say so once.
  if (lower.contains('socketexception') ||
      lower.contains('clientexception') ||
      lower.contains('failed host lookup') ||
      lower.contains('xmlhttprequest error') ||
      lower.contains('failed to fetch') ||
      lower.contains('connection refused') ||
      lower.contains('timeoutexception')) {
    return _withLead(m, 'Could not reach the server. Check the connection and try again.');
  }
  if (lower.contains('jwt expired') || lower.contains('refresh token')) {
    return _withLead(m, 'Your session has expired. Sign in again.');
  }
  // Postgrest and auth exceptions: their message, without the wrapper.
  m = m.replaceAllMapped(
    RegExp(r'(?:Postgrest|AuthApi|Auth|Storage|Functions?)Exception\(message: (.*?)(?:, (?:code|statusCode|details|hint|status):.*?)?\)',
        dotAll: true),
    (match) => _friendlyDbMessage(match.group(1)!.trim()),
  );
  m = m.replaceAll(RegExp(r'\b(?:Exception|Bad state|Invalid argument\(s\)|FormatException): '), '');
  m = m.replaceAll(RegExp(r"Instance of '[^']*'"), 'an unexpected error');
  return m;
}

/// A message before [plain] - "Failed to save:" - is kept as its lead.
String _withLead(String message, String plain) {
  final colon = message.indexOf(': ');
  if (colon <= 0 || colon > 60) return plain;
  final lead = message.substring(0, colon).trim();
  if (lead.contains('Exception') || lead.contains('(')) return plain;
  return '$lead. $plain';
}

/// The few database refusals people meet, in their words.
String _friendlyDbMessage(String raw) {
  final lower = raw.toLowerCase();
  if (lower.contains('row-level security') || lower.contains('permission denied')) {
    return 'you do not have permission to do this';
  }
  if (lower.contains('duplicate key')) return 'this already exists';
  if (lower.contains('violates foreign key')) return 'it is still linked to other records';
  if (lower.contains('violates not-null')) return 'a required field is empty';
  return raw;
}

/// Host widget wrapping the application to display top-right stacked toasts.
class ToastHost extends StatefulWidget {
  final Widget child;

  const ToastHost({super.key, required this.child});

  static int _activeHosts = 0;
  static bool get hasActiveHost => _activeHosts > 0;

  @override
  State<ToastHost> createState() => _ToastHostState();
}

class _ToastHostState extends State<ToastHost> {
  @override
  void initState() {
    super.initState();
    ToastHost._activeHosts++;
  }

  @override
  void dispose() {
    ToastHost._activeHosts--;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned.fill(
          child: Align(
            alignment: Alignment.topRight,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(top: 16, right: 20, left: 16),
                child: Obx(() {
                  final items = AppToast.toasts;
                  if (items.isEmpty) return const SizedBox.shrink();

                  return LayoutBuilder(
                    builder: (context, constraints) {
                      final isNarrow = constraints.maxWidth <= 540;
                      return SizedBox(
                        width: isNarrow ? double.infinity : 400,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final item in items)
                              ToastCard(
                                key: ValueKey(item.id),
                                item: item,
                                onDismiss: () => AppToast.dismiss(item.id),
                              ),
                          ],
                        ),
                      );
                    },
                  );
                }),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Animated card component for displaying an alert toast.
class ToastCard extends StatefulWidget {
  final ToastItem item;
  final VoidCallback onDismiss;

  const ToastCard({
    super.key,
    required this.item,
    required this.onDismiss,
  });

  @override
  State<ToastCard> createState() => _ToastCardState();
}

class _ToastCardState extends State<ToastCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animCtrl;
  late final Animation<double> _fadeAnim;
  late final Animation<Offset> _slideAnim;
  Timer? _autoDismissTimer;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );

    _fadeAnim = CurvedAnimation(
      parent: _animCtrl,
      curve: Curves.easeOut,
    );

    _slideAnim = Tween<Offset>(
      begin: const Offset(0.2, -0.15),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _animCtrl,
      curve: Curves.easeOutCubic,
    ));

    _animCtrl.forward();

    if (widget.item.duration != null) {
      _autoDismissTimer = Timer(widget.item.duration!, () {
        if (mounted) {
          _handleDismiss();
        }
      });
    }
  }

  @override
  void dispose() {
    _autoDismissTimer?.cancel();
    _autoDismissTimer = null;
    _animCtrl.dispose();
    super.dispose();
  }

  void _handleDismiss() async {
    _autoDismissTimer?.cancel();
    _autoDismissTimer = null;
    if (_animCtrl.isAnimating) return;
    await _animCtrl.reverse();
    if (mounted) {
      widget.onDismiss();
    } else {
      widget.onDismiss();
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;

    Color bgStart;
    Color bgEnd;
    Color borderColor;
    Color iconColor;
    IconData icon;
    String statusLabel;

    switch (item.type) {
      case ToastType.error:
        bgStart = const Color(0xFF991B1B); // Deep Crimson
        bgEnd = const Color(0xFF7F1D1D);
        borderColor = const Color(0xFFEF4444);
        iconColor = Colors.white;
        icon = LucideIcons.alertOctagon;
        statusLabel = 'ALERT';
        break;
      case ToastType.warning:
        bgStart = const Color(0xFF92400E); // Warm Ochre / Amber
        bgEnd = const Color(0xFF78350F);
        borderColor = const Color(0xFFF59E0B);
        iconColor = Colors.white;
        icon = LucideIcons.alertTriangle;
        statusLabel = 'WARNING';
        break;
      case ToastType.success:
        bgStart = const Color(0xFF065F46); // Clinical Emerald
        bgEnd = const Color(0xFF064E3B);
        borderColor = const Color(0xFF10B981);
        iconColor = Colors.white;
        icon = LucideIcons.checkCircle2;
        statusLabel = 'SUCCESS';
        break;
      case ToastType.info:
        bgStart = const Color(0xFF1E293B); // Deep Slate
        bgEnd = const Color(0xFF0F172A);
        borderColor = const Color(0xFF3B82F6);
        iconColor = const Color(0xFF60A5FA);
        icon = LucideIcons.info;
        statusLabel = 'INFO';
        break;
    }

    return FadeTransition(
      opacity: _fadeAnim,
      child: SlideTransition(
        position: _slideAnim,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [bgStart, bgEnd],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor, width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Severity icon
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, color: iconColor, size: 20),
                  ),
                  const SizedBox(width: 12),

                  // Title, message, and action
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                statusLabel,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                item.title,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.message,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.9),
                            fontSize: 13,
                            height: 1.35,
                          ),
                        ),
                        if (item.actionLabel != null && item.onAction != null) ...[
                          const SizedBox(height: 8),
                          InkWell(
                            onTap: () {
                              item.onAction!();
                              _handleDismiss();
                            },
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.3),
                                ),
                              ),
                              child: Text(
                                item.actionLabel!,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Dismiss button
                  Semantics(
                    button: true,
                    label: 'Dismiss',
                    child: InkWell(
                      key: const Key('toast_dismiss_button'),
                      onTap: _handleDismiss,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(LucideIcons.x, size: 14, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Internal controller to ensure AppToast state is reset when tests or workflows execute Get.reset().
class _ToastLifecycleController extends GetxController {
  @override
  void onClose() {
    AppToast.clearAll();
    super.onClose();
  }
}
