import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

/// The text sizes a user can pick, and how the pick reaches the screen.
///
/// The choice is a multiplier on top of the platform's own text size (the
/// phone's accessibility setting, the browser's zoom of text): someone who
/// already set their tablet to large text and picks 125% here gets both. The
/// product is capped at [max], the largest size the layouts are built and
/// tested for.
///
/// Every `Text` reads `MediaQuery.textScalerOf(context)`, so applying the
/// choice once, above the app (see [AppTextScaling]), is all a screen needs.
/// No widget multiplies a font size itself.
abstract final class AppTextScale {
  static const double normal = 1.0;

  /// The largest product of the platform's size and the user's choice.
  static const double max = 2.0;

  /// The choices offered, as multipliers.
  static const List<double> options = [1.0, 1.1, 1.25, 1.4, 1.6, 1.8, 2.0];

  /// "125%".
  static String label(double scale) => '${(scale * 100).round()}%';

  /// [value] as one of [options]: the nearest, so a value saved by an older
  /// or newer build still maps to something offered.
  static double normalize(num? value) {
    if (value == null || value.isNaN) return normal;
    return options.reduce(
      (a, b) => (a - value).abs() <= (b - value).abs() ? a : b,
    );
  }
}

/// The signed-in user's text size. `AuthController` sets it from the
/// profile as the user changes, and back to 100% on sign-out.
class AppTextScaleController extends GetxService {
  final RxDouble scale = AppTextScale.normal.obs;

  void apply(num? value) => scale.value = AppTextScale.normalize(value);

  void reset() => scale.value = AppTextScale.normal;
}

/// Applies the user's text size below it: wraps [child] in a [MediaQuery]
/// whose text scaler is the platform's times the user's choice.
///
/// Placed once, in the app's `builder`, above every route, dialog and the
/// shared-device lock, so all of them scale together.
class AppTextScaling extends StatelessWidget {
  final Widget child;
  const AppTextScaling({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<AppTextScaleController>()) return child;
    final controller = Get.find<AppTextScaleController>();
    return Obx(() {
      final scale = controller.scale.value;
      final platform = MediaQuery.textScalerOf(context);
      return MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: PreferenceTextScaler(
            platform: platform,
            preference: scale,
            maxScaleFactor: AppTextScale.max,
          ),
        ),
        child: child,
      );
    });
  }
}

/// The platform's text scaler with the user's preference on top, capped.
///
/// Keeps the platform's curve (Android scales small text more than large)
/// rather than flattening it to one factor.
@immutable
class PreferenceTextScaler extends TextScaler {
  final TextScaler platform;
  final double preference;
  final double maxScaleFactor;

  const PreferenceTextScaler({
    required this.platform,
    required this.preference,
    this.maxScaleFactor = AppTextScale.max,
  });

  @override
  double scale(double fontSize) => math.min(
    platform.scale(fontSize) * preference,
    fontSize * maxScaleFactor,
  );

  @override
  double get textScaleFactor => scale(14) / 14;

  @override
  bool operator ==(Object other) =>
      other is PreferenceTextScaler &&
      other.platform == platform &&
      other.preference == preference &&
      other.maxScaleFactor == maxScaleFactor;

  @override
  int get hashCode => Object.hash(platform, preference, maxScaleFactor);

  @override
  String toString() =>
      'PreferenceTextScaler($platform × $preference, ≤ $maxScaleFactor)';
}
