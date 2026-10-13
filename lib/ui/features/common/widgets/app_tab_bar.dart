import 'package:flutter/material.dart';

import '../../../../app/theme/app_theme.dart';

/// Item definition for [AppTabBar].
class AppTabItem<T> {
  final T value;
  final String label;
  final IconData? icon;
  final Widget? customTab;

  const AppTabItem({
    required this.value,
    required this.label,
    this.icon,
    this.customTab,
  });
}

/// The app's segmented control: a pill track with the selected tab raised
/// on it. Uses Flutter's [TabBar] under the hood wrapped in a
/// [DefaultTabController].
///
/// Survives large text: [height] is the height at 100% and grows with the
/// label, and the tabs scroll instead of cutting their labels short once the
/// labels no longer fit the width side by side.
class AppTabBar<T> extends StatelessWidget {
  final List<AppTabItem<T>> items;
  final T selectedValue;
  final ValueChanged<T>? onSelected;
  final bool isScrollable;
  /// The height at 100% text; grows with the user's text size.
  final double height;
  final Key? tabKey;
  final EdgeInsetsGeometry padding;
  final bool enabled;

  /// As wide as its labels need, not the whole row: for a switch that shares
  /// a header row with buttons. It still takes no more than the row has, and
  /// scrolls past that.
  final bool fitContent;

  const AppTabBar({
    super.key,
    required this.items,
    required this.selectedValue,
    this.onSelected,
    this.isScrollable = false,
    this.height = AppDimensions.tabBarMinHeight,
    this.tabKey,
    this.padding = const EdgeInsets.all(3),
    this.enabled = true,
    this.fitContent = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scaler = MediaQuery.textScalerOf(context);
    // Labels are measured in the font they are drawn in. Measured in the
    // engine's default they came out narrower, and a fitted bar cut its own
    // labels: "All orde…", "Take ho…".
    final font = Theme.of(context).textTheme.titleSmall ?? DefaultTextStyle.of(context).style;

    final selectedIndex = items.indexWhere((it) => it.value == selectedValue);
    final initialIndex = selectedIndex >= 0 ? selectedIndex : 0;

    Widget tabBar = DefaultTabController(
      key: ValueKey(selectedValue),
      length: items.length,
      initialIndex: initialIndex,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // At an enlarged text size, scroll rather than cut labels short.
          // At 100% the bar keeps the layout it always had.
          // Equal shares as wide as the widest label needs, when the row
          // has room for them.
          final fitted = fitContent ? _fittedWidth(scaler, font) : null;
          final fits = fitted != null && (!constraints.hasBoundedWidth || fitted <= constraints.maxWidth);
          final effectiveScrollable = !fits &&
              (isScrollable ||
                  !constraints.hasBoundedWidth ||
                  (AppDimensions.textFactor(context) > 1 &&
                      !_labelsFit(constraints.maxWidth, scaler, font)));
          return Container(
            width: fits ? fitted : null,
            height: AppDimensions.forText(context, height, fontSize: _labelSize),
            decoration: BoxDecoration(
              color: isDark ? colors.card : colors.fill,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: colors.border),
            ),
            padding: padding,
            child: TabBar(
              key: tabKey,
              isScrollable: effectiveScrollable,
              tabAlignment: effectiveScrollable ? TabAlignment.start : null,
              labelPadding: effectiveScrollable ? const EdgeInsets.symmetric(horizontal: 12) : null,
              indicatorSize: TabBarIndicatorSize.tab,
              dividerColor: Colors.transparent,
              labelColor: colors.textPrimary,
              unselectedLabelColor: colors.textMuted,
              labelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: _labelSize),
              unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: _labelSize),
              indicator: BoxDecoration(
                color: isDark ? colors.inset : colors.card,
                borderRadius: BorderRadius.circular(AppRadius.md),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.06),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              tabs: items.map((it) {
                if (it.customTab != null) return Tab(child: it.customTab);
                if (it.icon != null) {
                  return Tab(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(it.icon, size: 15),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            it.label,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return Tab(
                  child: Text(
                    it.label,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onTap: (index) {
                if (enabled && onSelected != null && index >= 0 && index < items.length) {
                  onSelected!(items[index].value);
                }
              },
            ),
          );
        },
      ),
    );

    if (!enabled || onSelected == null) {
      tabBar = IgnorePointer(
        child: Opacity(
          opacity: enabled ? 1.0 : 0.6,
          child: tabBar,
        ),
      );
    }

    return tabBar;
  }

  static const double _labelSize = 13;

  /// Whether every label fits, unclipped, in an equal share of [width].
  bool _labelsFit(double width, TextScaler scaler, TextStyle font) {
    if (items.isEmpty) return true;
    final share = (width - padding.horizontal) / items.length;
    return items.every((it) => it.customTab != null || _needed(it, scaler, font) <= share);
  }

  /// The width [fitContent] takes: one equal share per tab, each as wide as
  /// the widest label needs, and the track's padding and border. Null when a
  /// tab is custom and cannot be measured.
  double? _fittedWidth(TextScaler scaler, TextStyle font) {
    if (items.isEmpty || items.any((it) => it.customTab != null)) return null;
    final widest = items.map((it) => _needed(it, scaler, font)).reduce((a, b) => a > b ? a : b);
    return widest * items.length + padding.horizontal + 2;
  }

  /// A tab's label, its icon, and the tab's own padding.
  double _needed(AppTabItem<T> it, TextScaler scaler, TextStyle font) {
    final painter = TextPainter(
      text: TextSpan(
        text: it.label,
        style: font.copyWith(fontWeight: FontWeight.w600, fontSize: _labelSize),
      ),
      textScaler: scaler,
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    final needed = painter.width + (it.icon != null ? 15 + 6 : 0) + 2 * 16 + 4;
    painter.dispose();
    return needed.ceilToDouble();
  }
}
