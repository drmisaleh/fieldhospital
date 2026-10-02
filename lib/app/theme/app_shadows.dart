import 'package:flutter/widgets.dart';

import 'app_colors.dart';

/// The app is flat: cards have a border and no elevation. Where a surface is
/// lifted, it is one of these.
abstract final class AppShadows {
  /// A card that floats over others: a dashboard tile, a dossier panel.
  /// Black at 0.04 in light and 0.2 in dark, blur 10, 2 down.
  static List<BoxShadow> card(AppColors colors) => [
    BoxShadow(color: colors.shadow, blurRadius: 10, offset: const Offset(0, 2)),
  ];

  /// The thumb of a segmented control, the selected tab.
  static List<BoxShadow> raised(AppColors colors) => [
    BoxShadow(color: colors.shadow, blurRadius: 4, offset: const Offset(0, 1)),
  ];
}
