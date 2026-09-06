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
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  children: [
                    for (var i = 0; i < tabsCtrl.tabs.length; i++)
                      _DraggableTab(
                        key: ValueKey(tabsCtrl.tabs[i].id),
                        tab: tabsCtrl.tabs[i],
                        index: i,
                        isActive: tabsCtrl.tabs[i].id == activeId,
                        isDirty: tabsCtrl.isDirty(tabsCtrl.tabs[i]),
                        onSelect: () => tabsCtrl.activate(tabsCtrl.tabs[i].id),
                        onClose: () =>
                            _confirmClose(context, tabsCtrl, tabsCtrl.tabs[i]),
                        onTogglePin: () =>
                            tabsCtrl.togglePinned(tabsCtrl.tabs[i].id),
                        onDropped: (draggedId) =>
                            tabsCtrl.moveToIndex(draggedId, i),
                      ),
                  ],
                ),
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

/// A chip that can be picked up and dropped onto another to reorder.
///
/// Deliberately plain [Draggable]/[DragTarget] rather than
/// `ReorderableListView`. The reorderable builds its items during layout and
/// mutates the list from inside that pass, which — with Get rebuilding
/// synchronously and the routed page sharing the same layout pass — produced
/// "A _RenderLayoutBuilder was mutated in _RenderLayoutBuilder.performLayout"
/// on every drag. These widgets never take over layout, so the failure mode
/// does not exist.
class _DraggableTab extends StatelessWidget {
  final WorkspaceTab tab;
  final int index;
  final bool isActive;
  final bool isDirty;
  final VoidCallback onSelect;
  final VoidCallback onClose;
  final VoidCallback onTogglePin;
  final ValueChanged<String> onDropped;

  const _DraggableTab({
    super.key,
    required this.tab,
    required this.index,
    required this.isActive,
    required this.isDirty,
    required this.onSelect,
    required this.onClose,
    required this.onTogglePin,
    required this.onDropped,
  });

  @override
  Widget build(BuildContext context) {
    final chip = _TabChip(
      tab: tab,
      isActive: isActive,
      isDirty: isDirty,
      onSelect: onSelect,
      onClose: onClose,
      onTogglePin: onTogglePin,
    );

    return DragTarget<String>(
      onWillAcceptWithDetails: (details) => details.data != tab.id,
      onAcceptWithDetails: (details) => onDropped(details.data),
      builder: (context, candidate, rejected) => Row(
        children: [
          // Where the dragged tab will land.
          AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: candidate.isEmpty ? 0 : 3,
            height: 22,
            margin: EdgeInsets.symmetric(horizontal: candidate.isEmpty ? 0 : 2),
            decoration: BoxDecoration(
              color: tab.accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Draggable<String>(
            data: tab.id,
            axis: Axis.horizontal,
            dragAnchorStrategy: pointerDragAnchorStrategy,
            feedback: Material(
              color: Colors.transparent,
              child: Opacity(opacity: 0.9, child: chip),
            ),
            childWhenDragging: Opacity(opacity: 0.3, child: chip),
            child: chip,
          ),
        ],
      ),
    );
  }
}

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
          // Shares the gesture arena with the drag: a quick drag reorders, a
          // press-and-hold pins. Hesitating before dragging therefore pins
          // instead of picking the tab up.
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
