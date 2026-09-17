import 'package:flutter/material.dart';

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

/// A modern, styled TabBar replacement for SegmentedButton.
/// Uses Flutter's [TabBar] under the hood wrapped in a [DefaultTabController].
class AppTabBar<T> extends StatelessWidget {
  final List<AppTabItem<T>> items;
  final T selectedValue;
  final ValueChanged<T>? onSelected;
  final bool isScrollable;
  final double height;
  final Key? tabKey;
  final EdgeInsetsGeometry padding;
  final bool enabled;

  const AppTabBar({
    super.key,
    required this.items,
    required this.selectedValue,
    this.onSelected,
    this.isScrollable = false,
    this.height = 42,
    this.tabKey,
    this.padding = const EdgeInsets.all(3),
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final selectedIndex = items.indexWhere((it) => it.value == selectedValue);
    final initialIndex = selectedIndex >= 0 ? selectedIndex : 0;

    Widget tabBar = DefaultTabController(
      key: ValueKey(selectedValue),
      length: items.length,
      initialIndex: initialIndex,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final effectiveScrollable = isScrollable || !constraints.hasBoundedWidth;
          return Container(
            height: height,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              ),
            ),
            padding: padding,
            child: TabBar(
              key: tabKey,
              isScrollable: effectiveScrollable,
              tabAlignment: effectiveScrollable ? TabAlignment.start : null,
              labelPadding: effectiveScrollable ? const EdgeInsets.symmetric(horizontal: 12) : null,
              indicatorSize: TabBarIndicatorSize.tab,
              dividerColor: Colors.transparent,
              labelColor: isDark ? Colors.white : const Color(0xFF0F172A),
              unselectedLabelColor: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              labelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
              indicator: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : Colors.white,
                borderRadius: BorderRadius.circular(8),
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
}
