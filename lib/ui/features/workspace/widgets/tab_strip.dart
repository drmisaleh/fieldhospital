import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../controllers/tabs_controller.dart';
import '../models/workspace_tab.dart';

/// The row of open charts above the workspace content.
///
/// Hidden entirely when nothing is open, so the app looks unchanged until the
/// clinician actually opens a patient.
class TabStrip extends StatelessWidget {
  const TabStrip({super.key});

  static const double height = 44;

  @override
  Widget build(BuildContext context) {
    final tabsCtrl = Get.find<TabsController>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Obx(() {
      if (tabsCtrl.tabs.isEmpty) return const SizedBox.shrink();

      final activeId = tabsCtrl.activeId.value;

      return Container(
        height: height,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0B1220) : const Color(0xFFF1F5F9),
          border: Border(
            bottom: BorderSide(
              color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
            ),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: ReorderableListView.builder(
                scrollDirection: Axis.horizontal,
                buildDefaultDragHandles: false,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                itemCount: tabsCtrl.tabs.length,
                // Deferred a frame on purpose. Obx rebuilds synchronously
                // when the list changes, so reordering inline would rebuild
                // this ReorderableListView from inside its own callback while
                // the drag is still settling. setState-based state gets this
                // for free; Get does not.
                onReorderItem: (oldIndex, newIndex) =>
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => tabsCtrl.reorder(oldIndex, newIndex),
                    ),
                proxyDecorator: (child, index, animation) =>
                    Material(color: Colors.transparent, child: child),
                itemBuilder: (context, index) {
                  final tab = tabsCtrl.tabs[index];
                  return ReorderableDragStartListener(
                    key: ValueKey(tab.id),
                    index: index,
                    child: _TabChip(
                      tab: tab,
                      isActive: tab.id == activeId,
                      onSelect: () => tabsCtrl.activate(tab.id),
                      onClose: () => _confirmClose(context, tabsCtrl, tab),
                      isDirty: tabsCtrl.isDirty(tab),
                      onTogglePin: () => tabsCtrl.togglePinned(tab.id),
                    ),
                  );
                },
              ),
            ),
            if (tabsCtrl.tabs.length > 1)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: IconButton(
                  iconSize: 16,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Close all unpinned charts',
                  icon: const Icon(LucideIcons.xCircle),
                  onPressed: () => _confirmCloseAll(context, tabsCtrl),
                ),
              ),
          ],
        ),
      );
    });
  }

  Future<void> _confirmClose(
    BuildContext context,
    TabsController tabsCtrl,
    WorkspaceTab tab,
  ) async {
    if (!tabsCtrl.isDirty(tab)) {
      tabsCtrl.close(tab.id);
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard unsaved changes?'),
        // Naming the patient is deliberate: the whole hazard of several open
        // charts is acting on the wrong one.
        content: Text(
          '${tab.title} has unsaved work. Closing this tab discards it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep open'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true) tabsCtrl.close(tab.id);
  }

  Future<void> _confirmCloseAll(
    BuildContext context,
    TabsController tabsCtrl,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Close all charts?'),
        content: const Text(
          'Pinned charts and charts with unsaved work stay open.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Close all'),
          ),
        ],
      ),
    );
    if (confirmed == true) tabsCtrl.closeAll();
  }
}

/// Glyph distinguishing a record tab from a patient chart. Charts get the
/// plain colour dot instead.
IconData? _kindIcon(TabKind kind) => switch (kind) {
  TabKind.surgery => LucideIcons.scissors,
  TabKind.labRequest => LucideIcons.beaker,
  TabKind.radiologyRequest => LucideIcons.eye,
  TabKind.patient || TabKind.encounter => null,
};

class _TabChip extends StatelessWidget {
  final WorkspaceTab tab;
  final bool isActive;
  final bool isDirty;
  final VoidCallback onSelect;
  final VoidCallback onClose;
  final VoidCallback onTogglePin;

  const _TabChip({
    required this.tab,
    required this.isActive,
    required this.isDirty,
    required this.onSelect,
    required this.onClose,
    required this.onTogglePin,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = tab.accent;

    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Tooltip(
        // A record tab is titled with its patient, so two dossiers for one
        // patient read alike in the strip. The subtitle is what tells them
        // apart, and it does not fit inline.
        message: [tab.title, tab.subtitle].whereType<String>().join(' · '),
        child: Material(
        color: isActive
            ? (isDark ? const Color(0xFF1E293B) : Colors.white)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onSelect,
          onLongPress: onTogglePin,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 220),
            padding: const EdgeInsets.only(left: 10, right: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isActive
                    ? accent
                    : (isDark
                          ? const Color(0xFF1E293B)
                          : const Color(0xFFE2E8F0)),
                width: isActive ? 1.5 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Per-patient colour: the fastest way to notice you are on the
                // wrong chart. See docs/patient-tabs-design.md §5.1.
                if (_kindIcon(tab.kind) case final icon?)
                  Icon(icon, size: 12, color: accent)
                else
                  Container(
                    width: 8,
                    height: 8,
                    decoration:
                        BoxDecoration(color: accent, shape: BoxShape.circle),
                  ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    tab.title,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                      color: isActive
                          ? theme.textTheme.bodyLarge?.color
                          : theme.textTheme.bodySmall?.color,
                    ),
                  ),
                ),
                if (isDirty)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Tooltip(
                      message: 'Unsaved changes',
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.error,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ),
                if (tab.pinned)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Icon(LucideIcons.pin, size: 12),
                  ),
                IconButton(
                  iconSize: 13,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(),
                  tooltip: 'Close ${tab.title}',
                  icon: const Icon(LucideIcons.x),
                  onPressed: onClose,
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
