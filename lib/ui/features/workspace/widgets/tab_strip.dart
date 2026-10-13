import 'package:flutter/material.dart';
import '../../../../app/theme/app_theme.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../common/command_palette/widgets/command_palette_trigger_button.dart';
import '../../notifications/widgets/notification_bell.dart';
import '../controllers/tabs_controller.dart';
import '../models/workspace_portal.dart';
import '../models/workspace_tab.dart';

/// The row of open charts above the workspace content, and the workspace's
/// only piece of always-present chrome.
///
/// The strip used to hide itself when no chart was open. It now renders on
/// every authenticated route, because it carries the notification bell: the
/// workspace header appears on dashboard sections only, so a bell living there
/// vanished exactly when a clinician was deepest in a chart and most needed to
/// be told a result had come back. An alerting surface that disappears during
/// clinical work is not an alerting surface.
///
/// Portals open as tabs too, grouped at the front and set apart from the
/// charts by a gap. With nothing open the bar is empty apart from the bell.
class TabStrip extends StatelessWidget {
  final bool showMenuButton;
  final bool showCommandPalette;

  const TabStrip({super.key, this.showMenuButton = false, this.showCommandPalette = true});

  /// 40 at 100% text, plus what the 12pt tab titles gain at the user's
  /// text size.
  static double heightOf(BuildContext context) =>
      AppDimensions.forText(context, AppDimensions.tabStripMinHeight, fontSize: 12);

  @override
  Widget build(BuildContext context) {
    final tabsCtrl = Get.find<TabsController>();
    final height = heightOf(context);
    final colors = context.colors;

    return Obx(() {
      final activeId = tabsCtrl.activeId.value;
      final borderColor = colors.tabStripBorder;
      final stripBg = colors.tabStrip;

      return Container(
        height: height,
        decoration: BoxDecoration(
          color: stripBg,
          border: Border(
            bottom: BorderSide(
              color: borderColor,
              width: 1,
            ),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showMenuButton) ...[
              Builder(
                builder: (scaffoldContext) => IconButton(
                  key: const Key('mobile-tab-strip-menu-button'),
                  iconSize: 18,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Open navigation menu',
                  icon: const Icon(LucideIcons.menu),
                  onPressed: () {
                    Scaffold.maybeOf(scaffoldContext)?.openDrawer();
                  },
                ),
              ),
              Container(
                width: 1,
                height: height,
                color: borderColor,
              ),
            ],
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.zero,
                child: SizedBox(
                  height: height,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < tabsCtrl.tabs.length; i++) ...[
                        // Between the portals and the charts.
                        if (i > 0 &&
                            tabsCtrl.tabs[i - 1].kind == TabKind.portal &&
                            tabsCtrl.tabs[i].kind != TabKind.portal)
                          const SizedBox(width: AppSpacing.sm),
                        _RevealWhenActive(
                          key: ValueKey(tabsCtrl.tabs[i].id),
                          active: tabsCtrl.tabs[i].id == activeId,
                          child: _DraggableTab(
                          tab: tabsCtrl.tabs[i],
                          startsGroup: i == 0 ||
                              (tabsCtrl.tabs[i - 1].kind == TabKind.portal) !=
                                  (tabsCtrl.tabs[i].kind == TabKind.portal),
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
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            // Trailing chrome, rendered unconditionally: the bell needs one
            // fixed home on every route, not a position that moves with how
            // many charts happen to be open. The divider is drawn only when
            // there are chips to divide it from.
            Container(
              height: height,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(
                    color: tabsCtrl.tabs.isEmpty
                        ? Colors.transparent
                        : borderColor,
                    width: 1,
                  ),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (tabsCtrl.recordTabs.length > 1)
                    IconButton(
                      iconSize: 16,
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Close all unpinned charts',
                      icon: const Icon(LucideIcons.xCircle),
                      onPressed: () => _confirmCloseAll(context, tabsCtrl),
                    ),
                  if (showCommandPalette) ...[
                    const SizedBox(width: 4),
                    const CommandPaletteTriggerButton(minimal: true),
                    const SizedBox(width: 2),
                  ],
                  const NotificationBell(),
                ],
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

/// Glyph distinguishing a record or portal tab from a patient chart. Charts
/// get the plain colour dot instead.
IconData? _kindIcon(WorkspaceTab tab) => switch (tab.kind) {
  TabKind.surgery => LucideIcons.scissors,
  TabKind.labRequest => LucideIcons.beaker,
  TabKind.radiologyRequest => LucideIcons.eye,
  TabKind.portal =>
    WorkspacePortal.forKey(tab.recordId ?? '')?.icon ?? LucideIcons.layoutGrid,
  // A profile and a visit of the same patient share a name and a colour;
  // the icon tells them apart.
  TabKind.patient => LucideIcons.user,
  TabKind.encounter => LucideIcons.clipboardList,
};

/// Scrolls its tab into view when it becomes the active one. On a phone the
/// strip shows two or three tabs; opening the ER from the menu left its tab
/// off-screen, so nothing in the strip said where you were.
class _RevealWhenActive extends StatefulWidget {
  final bool active;
  final Widget child;

  const _RevealWhenActive({super.key, required this.active, required this.child});

  @override
  State<_RevealWhenActive> createState() => _RevealWhenActiveState();
}

class _RevealWhenActiveState extends State<_RevealWhenActive> {
  @override
  void initState() {
    super.initState();
    if (widget.active) _reveal();
  }

  @override
  void didUpdateWidget(_RevealWhenActive old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: const Duration(milliseconds: 200),
      );
      // keepVisibleAtEnd only scrolls forward; a tab off the start needs
      // the other policy.
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        duration: const Duration(milliseconds: 200),
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The colour a tab is marked with. A portal's is neutral: the per-patient
/// hues tell charts apart, and a portal wearing one would read as a patient.
Color _accentOf(BuildContext context, WorkspaceTab tab) =>
    tab.kind == TabKind.portal ? context.colors.textSecondary : tab.accent;

/// A boxy tab that can be picked up and dropped onto another to reorder.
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
  final bool startsGroup;
  final bool isActive;
  final bool isDirty;
  final VoidCallback onSelect;
  final VoidCallback onClose;
  final VoidCallback onTogglePin;
  final ValueChanged<String> onDropped;

  const _DraggableTab({
    required this.tab,
    required this.startsGroup,
    required this.isActive,
    required this.isDirty,
    required this.onSelect,
    required this.onClose,
    required this.onTogglePin,
    required this.onDropped,
  });

  @override
  Widget build(BuildContext context) {
    final tabBox = _TabBox(
      tab: tab,
      startsGroup: startsGroup,
      isActive: isActive,
      isDirty: isDirty,
      onSelect: onSelect,
      onClose: onClose,
      onTogglePin: onTogglePin,
    );

    return DragTarget<String>(
      onWillAcceptWithDetails: (details) => details.data != tab.id,
      onAcceptWithDetails: (details) => onDropped(details.data),
      builder: (context, candidate, rejected) => SizedBox(
        height: TabStrip.heightOf(context),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Where the dragged tab will land.
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: candidate.isEmpty ? 0 : 3,
              margin: EdgeInsets.symmetric(horizontal: candidate.isEmpty ? 0 : 1),
              decoration: BoxDecoration(
                color: _accentOf(context, tab),
              ),
            ),
            Draggable<String>(
              data: tab.id,
              axis: Axis.horizontal,
              dragAnchorStrategy: pointerDragAnchorStrategy,
              feedback: Material(
                color: Colors.transparent,
                child: SizedBox(
                  height: TabStrip.heightOf(context),
                  child: Opacity(opacity: 0.9, child: tabBox),
                ),
              ),
              childWhenDragging: Opacity(opacity: 0.3, child: tabBox),
              child: tabBox,
            ),
          ],
        ),
      ),
    );
  }
}

class _TabBox extends StatefulWidget {
  final WorkspaceTab tab;
  final bool startsGroup;
  final bool isActive;
  final bool isDirty;
  final VoidCallback onSelect;
  final VoidCallback onClose;
  final VoidCallback onTogglePin;

  const _TabBox({
    required this.tab,
    required this.startsGroup,
    required this.isActive,
    required this.isDirty,
    required this.onSelect,
    required this.onClose,
    required this.onTogglePin,
  });

  @override
  State<_TabBox> createState() => _TabBoxState();
}

class _TabBoxState extends State<_TabBox> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = _accentOf(context, widget.tab);
    final isPortal = widget.tab.kind == TabKind.portal;

    final colors = context.colors;
    final borderColor = colors.tabStripBorder;
    final activeBg = isDark ? colors.inset : colors.card;
    final inactiveBg = colors.tabStrip;
    final hoverBg = isDark ? const Color(0xFF162032) : const Color(0xFFE2E8F0);

    final bg = widget.isActive
        ? activeBg
        : (_isHovered ? hoverBg : inactiveBg);

    return Tooltip(
      // A record tab is titled with its patient, so two dossiers for one
      // patient read alike in the strip. The subtitle is what tells them
      // apart, and it does not fit inline.
      message: [widget.tab.title, widget.tab.subtitle]
          .whereType<String>()
          .join(' · '),
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: Material(
          color: bg,
          child: InkWell(
            onTap: widget.onSelect,
            // Shares the gesture arena with the drag: a quick drag reorders, a
            // press-and-hold pins. Hesitating before dragging therefore pins
            // instead of picking the tab up.
            onLongPress: widget.onTogglePin,
            onSecondaryTap: widget.onTogglePin,
            child: Container(
              height: TabStrip.heightOf(context),
              constraints: BoxConstraints(
                // A portal's title is one short word; a chart's is a name.
                minWidth: AppDimensions.scaled(context, isPortal ? 72 : 120),
                maxWidth: AppDimensions.scaled(context, 220),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                border: Border(
                  // Top indicator line: vibrant accent line when active
                  top: BorderSide(
                    color: widget.isActive ? accent : Colors.transparent,
                    width: 3,
                  ),
                  // Right vertical divider separating adjacent boxes
                  right: BorderSide(
                    color: borderColor,
                    width: 1,
                  ),
                  // Left vertical divider for the first tab of each group
                  left: widget.startsGroup
                      ? BorderSide(
                          color: borderColor,
                          width: 1,
                        )
                      : BorderSide.none,
                  // Bottom border: fuses seamlessly with workspace when active,
                  // or completes the strip bottom rail when inactive.
                  bottom: BorderSide(
                    color: widget.isActive ? activeBg : borderColor,
                    width: 1,
                  ),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Per-patient colour / kind icon
                  if (_kindIcon(widget.tab) case final icon?)
                    Icon(icon, size: 13, color: accent)
                  else
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      widget.tab.title,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        fontWeight:
                            widget.isActive ? FontWeight.w600 : FontWeight.w500,
                        color: widget.isActive
                            ? context.colors.textPrimary
                            : context.colors.textMuted,
                      ),
                    ),
                  ),
                  if (widget.isDirty)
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
                  if (widget.tab.pinned)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Icon(
                        LucideIcons.pin,
                        size: 11,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B),
                      ),
                    ),
                  const SizedBox(width: 6),
                  Tooltip(
                    message: 'Close ${widget.tab.title}',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(4),
                      onTap: widget.onClose,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          LucideIcons.x,
                          size: 13,
                          color: widget.isActive
                              ? (isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B))
                              : (_isHovered
                                  ? (isDark
                                      ? const Color(0xFFE2E8F0)
                                      : const Color(0xFF334155))
                                  : (isDark
                                      ? const Color(0xFF475569)
                                      : const Color(0xFF94A3B8))),
                        ),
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
