import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../common/widgets/app_toast.dart';
import '../../../controllers/clinical_note_composer_controller.dart';
import '../../../controllers/encounter_draft_workspace.dart';
import '../../clinical_note_composer.dart';
import '../../structured_note_body.dart';
import 'draft_note_type_picker.dart';

/// The composer for [ws]'s open draft, the same wherever it is mounted.
///
/// Call this inside an `Obx`: it reads `ws.composer` and `ws.linksTick`, so
/// the host rebuilds when the draft changes and when smart-link data lands.
///
/// Keyed by the controller instance. The notes tab and the floating panel
/// never show the composer in the same frame, so when the dock flips the
/// element moves rather than remounts, and the cursor, selection and preview
/// mode go with it. A different draft is a different controller and gets a
/// fresh editor, which is what its `initState` expects.
Widget buildDraftComposer(EncounterDraftWorkspace ws) {
  final c = ws.composer.value;
  if (c == null) return const SizedBox.shrink();
  // Subscribe: the smart-link context is rebuilt when results arrive.
  ws.linksTick.value;
  final note = c.note;
  return ClinicalNoteComposer(
    key: GlobalObjectKey(c),
    controller: c,
    showSidebar: false,
    sections: composerSectionsFor(note, template: noteSectionTemplateOf(note)),
    structuredBody: structuredNoteBodyFor(c),
    smartLinkContext: ws.smartLinks?.build(),
    focusRequests: ws.focusRequests,
    onSigned: () {
      ws.onSigned();
      AppToast.success('Note signed', 'It can no longer be edited.');
    },
  );
}

/// Ask before the draft leaves the screen for good.
///
/// Three answers: keep writing, throw the draft away, or save and close. The
/// wording depends on whether the server already has everything typed.
Future<void> confirmCloseDraft(
  BuildContext context,
  EncounterDraftWorkspace ws,
) async {
  final composer = ws.composer.value;
  if (composer == null) return;

  final hasUnsaved = composer.hasUnsavedWork;
  final action = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Close Draft Workspace?'),
      content: Text(
        hasUnsaved
            ? 'You have unsaved changes. Would you like to save this draft before closing?'
            : 'Your draft is safely saved on this encounter. You can resume editing it at any time from the notes list.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop('cancel'),
          child: const Text('Cancel'),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: Colors.red),
          onPressed: () => Navigator.of(ctx).pop('discard'),
          child: const Text('Discard Draft'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop('save_close'),
          child: const Text('Save & Close'),
        ),
      ],
    ),
  );

  if (action == null || action == 'cancel') return;

  if (action == 'discard') {
    if (await ws.close(discard: true)) {
      AppToast.info('Draft discarded', 'The draft note was removed.');
    } else {
      AppToast.warning(
        'Draft not deleted',
        'It is off screen but still on the notes list; remove it from there.',
      );
    }
  } else if (action == 'save_close') {
    if (await ws.close()) {
      AppToast.success('Draft saved', 'You can resume it from the notes list.');
    } else {
      AppToast.error(
        'Draft not saved',
        'It stays open so nothing is lost. Try again when the connection is back.',
      );
    }
  }
}

/// Wraps the encounter view and puts the draft composer where the workspace
/// says: floating over the whole view, app bar and all, or in a column
/// beside it that the view gives up width for.
///
/// The view is always at `Row > Expanded > Stack`, whatever the dock, so
/// changing dock never remounts the chart.
class EncounterDraftHost extends StatelessWidget {
  final EncounterDraftWorkspace workspace;
  final bool canDock;
  final VoidCallback? onDock;
  final Widget child;

  const EncounterDraftHost({
    super.key,
    required this.workspace,
    required this.child,
    this.canDock = true,
    this.onDock,
  });

  /// The chart keeps at least this much beside a side column; narrower than
  /// that and the column shows as a floating panel instead.
  static const double minChartWidth = 400;

  static double _maxSideWidth(double total) =>
      total - minChartWidth - _SideDivider.width;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final total = constraints.maxWidth;
        // The same threshold the workspace uses to offer the side dock as
        // a default: the column's minimum, the chart's, and the divider.
        final sideFits =
            total >= EncounterDraftWorkspace.sideDockMinScreenWidth;
        return Obx(() {
          final ws = workspace;
          final showSide = ws.isSide && sideFits;
          final maxSide = _maxSideWidth(total);
          final sideWidth = showSide
              ? ws.sideWidth.value.clamp(
                  EncounterDraftWorkspace.minPanelWidth,
                  maxSide,
                )
              : 0.0;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    child,
                    EncounterDraftPanel(
                      workspace: ws,
                      canDock: canDock,
                      onDock: onDock,
                      canPinSide: sideFits,
                      // A side column that does not fit shows as a panel.
                      showWhenSide: !sideFits,
                    ),
                  ],
                ),
              ),
              if (showSide) ...[
                _SideDivider(workspace: ws, maxWidth: maxSide),
                SizedBox(
                  width: sideWidth,
                  child: _SidePanel(
                    workspace: ws,
                    canDock: canDock,
                    onDock: onDock,
                  ),
                ),
              ],
            ],
          );
        });
      },
    );
  }
}

/// The grab bar between the chart and the side column.
class _SideDivider extends StatelessWidget {
  final EncounterDraftWorkspace workspace;
  final double maxWidth;

  const _SideDivider({required this.workspace, required this.maxWidth});

  static const double width = 8;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        key: const Key('draft-side-divider'),
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        // The column is on the right: dragging left widens it.
        onHorizontalDragUpdate: (d) =>
            workspace.resizeSide(-d.delta.dx, maxWidth),
        onHorizontalDragEnd: (_) => workspace.commitSideWidth(),
        child: Container(
          width: width,
          color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
          alignment: Alignment.center,
          child: Icon(
            LucideIcons.gripVertical,
            size: 12,
            color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
          ),
        ),
      ),
    );
  }
}

/// The composer as a column beside the chart.
class _SidePanel extends StatelessWidget {
  final EncounterDraftWorkspace workspace;
  final bool canDock;
  final VoidCallback? onDock;

  const _SidePanel({
    required this.workspace,
    required this.canDock,
    required this.onDock,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final composer = workspace.composer.value;
    if (composer == null) return const SizedBox.shrink();
    // Outside the chart's Scaffold, so the keyboard is this widget's to
    // avoid.
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return Material(
      key: const Key('draft-side-panel'),
      color: isDark ? const Color(0xFF0F172A) : Colors.white,
      child: Padding(
        padding: EdgeInsets.only(bottom: inset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _DraftPanelHeader(
              workspace: workspace,
              composer: composer,
              bounds: Size.zero,
              movable: false,
              maximized: false,
              showSizeControls: false,
              onPinSide: null,
              onFloat: workspace.undock,
              canDock: canDock,
              onDock: onDock,
              isDark: isDark,
            ),
            Expanded(child: Obx(() => buildDraftComposer(workspace))),
          ],
        ),
      ),
    );
  }
}

/// The draft composer floating over the encounter view.
///
/// A child of the `Stack` around the chart's tab view. It draws nothing
/// unless the workspace is floating; then a panel the clinician can drag by
/// its header, resize by its edges, maximize, minimize to a pill, hide, or
/// dock back into the Notes tab. The chart underneath stays live: there is
/// no barrier, and focus follows whichever of the two was tapped last.
///
/// Geometry is decided from the `LayoutBuilder`'s constraints, never from
/// `MediaQuery.viewInsets`: the encounter `Scaffold` resizes its body for the
/// keyboard, so the body's insets are always zero and its constraints already
/// shrink. When the body is too short to hold a panel and the chart, the
/// panel takes the whole body and the size controls disappear.
class EncounterDraftPanel extends StatefulWidget {
  final EncounterDraftWorkspace workspace;

  /// Whether the Notes tab is available to dock back into. False in MCI
  /// rapid mode, where the Notes tab is not shown and a docked draft would
  /// be unreachable.
  final bool canDock;

  /// Called after the workspace has docked, so the host can show the Notes
  /// tab.
  final VoidCallback? onDock;

  /// Whether a "pin beside the chart" button is offered: only when the
  /// screen has room for a column and the chart.
  final bool canPinSide;

  /// Show the panel when the workspace is docked to the side as well as when
  /// floating. The host sets this when the screen has no room for a column.
  final bool showWhenSide;

  const EncounterDraftPanel({
    super.key,
    required this.workspace,
    this.canDock = true,
    this.onDock,
    this.canPinSide = false,
    this.showWhenSide = false,
  });

  static const double wideBreakpoint = 768;

  /// Below this body height the panel is always full-body.
  static const double shortBodyHeight = 520;

  @override
  State<EncounterDraftPanel> createState() => _EncounterDraftPanelState();
}

class _EncounterDraftPanelState extends State<EncounterDraftPanel> {
  final FocusScopeNode _focus = FocusScopeNode(debugLabel: 'draft-panel');

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ws = widget.workspace;
    return Obx(() {
      final composer = ws.composer.value;
      final dock = ws.dock.value;
      final shown =
          dock == DraftDock.floating ||
          (dock == DraftDock.side && widget.showWhenSide);
      if (composer == null || !shown) return const SizedBox.shrink();
      // Read every Rx here, inside the Obx. The LayoutBuilder below runs
      // during layout, outside the reactive capture.
      final size = ws.size.value;
      final frame = ws.frame.value;
      final focused = ws.focused.value;

      return Positioned.fill(
        child: LayoutBuilder(
          builder: (context, constraints) {
            // The panel sits outside the chart's Scaffold now, so the
            // keyboard is not already taken out of its constraints.
            final inset = MediaQuery.viewInsetsOf(context).bottom;
            final bounds = Size(
              constraints.maxWidth,
              (constraints.maxHeight - inset).clamp(0.0, double.infinity),
            );
            final wide = bounds.width >= EncounterDraftPanel.wideBreakpoint;
            final short = bounds.height < EncounterDraftPanel.shortBodyHeight;

            if (size == DraftPanelSize.minimized && !short) {
              return Stack(
                children: [
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: _DraftPill(workspace: ws, composer: composer),
                  ),
                ],
              );
            }

            final fullBody = short || size == DraftPanelSize.maximized;
            final rect = fullBody
                ? Offset.zero & bounds
                : (frame == null
                      ? EncounterDraftWorkspace.defaultFrame(
                          bounds,
                          wideBreakpoint: EncounterDraftPanel.wideBreakpoint,
                        )
                      : ws.frameIn(
                          bounds,
                          wideBreakpoint: EncounterDraftPanel.wideBreakpoint,
                        ));

            return Stack(
              children: [
                Positioned.fromRect(
                  rect: rect,
                  child: _DraftPanelBody(
                    key: const Key('draft-panel'),
                    workspace: ws,
                    composer: composer,
                    focusNode: _focus,
                    bounds: bounds,
                    focused: focused,
                    maximized: size == DraftPanelSize.maximized,
                    showSizeControls: !short,
                    movable: !fullBody && wide,
                    resizable: !fullBody,
                    resizeAllEdges: wide,
                    canPinSide: widget.canPinSide,
                    canDock: widget.canDock,
                    onDock: widget.onDock,
                  ),
                ),
              ],
            );
          },
        ),
      );
    });
  }
}

class _DraftPanelBody extends StatelessWidget {
  final EncounterDraftWorkspace workspace;
  final ClinicalNoteComposerController composer;
  final FocusScopeNode focusNode;
  final Size bounds;
  final bool focused;
  final bool maximized;
  final bool showSizeControls;
  final bool movable;
  final bool resizable;

  /// Wide layouts resize from every edge; a full-width sheet only from the
  /// top.
  final bool resizeAllEdges;
  final bool canPinSide;
  final bool canDock;
  final VoidCallback? onDock;

  const _DraftPanelBody({
    super.key,
    required this.workspace,
    required this.composer,
    required this.focusNode,
    required this.bounds,
    required this.focused,
    required this.maximized,
    required this.showSizeControls,
    required this.movable,
    required this.resizable,
    required this.resizeAllEdges,
    required this.canPinSide,
    required this.canDock,
    required this.onDock,
  });

  static const double _grip = 8;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF0F172A) : Colors.white;
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
    final radius = BorderRadius.circular(maximized ? 0 : 12);

    final panel = FocusScope(
      node: focusNode,
      onFocusChange: (has) => workspace.focused.value = has,
      child: Listener(
        // Any touch on the panel makes it the focused one; tapping the chart
        // underneath moves focus there through the usual route.
        onPointerDown: (_) {
          if (!focusNode.hasFocus) focusNode.requestFocus();
        },
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 120),
          opacity: focused ? 1 : 0.94,
          child: Material(
            elevation: focused ? 12 : 4,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            color: surface,
            shadowColor: Colors.black.withValues(alpha: 0.35),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(
                  color: focused ? const Color(0xFF0D9488) : border,
                  width: focused ? 1.5 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _DraftPanelHeader(
                    workspace: workspace,
                    composer: composer,
                    bounds: bounds,
                    movable: movable,
                    maximized: maximized,
                    showSizeControls: showSizeControls,
                    onPinSide: canPinSide ? workspace.pinSide : null,
                    onFloat: null,
                    canDock: canDock,
                    onDock: onDock,
                    isDark: isDark,
                  ),
                  Expanded(child: Obx(() => buildDraftComposer(workspace))),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (!resizable) return panel;

    return Stack(
      children: [
        Positioned.fill(child: panel),
        ..._resizeHandles(),
      ],
    );
  }

  List<Widget> _resizeHandles() {
    Widget handle(
      DraftPanelEdge edge,
      MouseCursor cursor, {
      double? left,
      double? top,
      double? right,
      double? bottom,
      double? width,
      double? height,
    }) {
      return Positioned(
        left: left,
        top: top,
        right: right,
        bottom: bottom,
        width: width,
        height: height,
        child: MouseRegion(
          cursor: cursor,
          child: GestureDetector(
            key: Key('draft-panel-resize-${edge.name}'),
            behavior: HitTestBehavior.translucent,
            dragStartBehavior: DragStartBehavior.down,
            onPanUpdate: (d) => workspace.resize(edge, d.delta, bounds),
            onPanEnd: (_) => workspace.commitFrame(),
            child: const SizedBox.expand(),
          ),
        ),
      );
    }

    const g = _grip;
    const corner = 2 * _grip;

    final top = handle(
      DraftPanelEdge.top,
      SystemMouseCursors.resizeUpDown,
      left: corner,
      right: corner,
      top: 0,
      height: g,
    );
    if (!resizeAllEdges) return [top];

    return [
      top,
      handle(
        DraftPanelEdge.bottom,
        SystemMouseCursors.resizeUpDown,
        left: corner,
        right: corner,
        bottom: 0,
        height: g,
      ),
      handle(
        DraftPanelEdge.left,
        SystemMouseCursors.resizeLeftRight,
        top: corner,
        bottom: corner,
        left: 0,
        width: g,
      ),
      handle(
        DraftPanelEdge.right,
        SystemMouseCursors.resizeLeftRight,
        top: corner,
        bottom: corner,
        right: 0,
        width: g,
      ),
      handle(
        DraftPanelEdge.topLeft,
        SystemMouseCursors.resizeUpLeftDownRight,
        left: 0,
        top: 0,
        width: corner,
        height: corner,
      ),
      handle(
        DraftPanelEdge.topRight,
        SystemMouseCursors.resizeUpRightDownLeft,
        right: 0,
        top: 0,
        width: corner,
        height: corner,
      ),
      handle(
        DraftPanelEdge.bottomLeft,
        SystemMouseCursors.resizeUpRightDownLeft,
        left: 0,
        bottom: 0,
        width: corner,
        height: corner,
      ),
      handle(
        DraftPanelEdge.bottomRight,
        SystemMouseCursors.resizeUpLeftDownRight,
        right: 0,
        bottom: 0,
        width: corner,
        height: corner,
      ),
    ];
  }
}

class _DraftPanelHeader extends StatelessWidget {
  final EncounterDraftWorkspace workspace;
  final ClinicalNoteComposerController composer;
  final Size bounds;
  final bool movable;
  final bool maximized;
  final bool showSizeControls;

  /// Offered on a floating panel: move it beside the chart.
  final VoidCallback? onPinSide;

  /// Offered on the side column: pop it out as a floating panel.
  final VoidCallback? onFloat;
  final bool canDock;
  final VoidCallback? onDock;
  final bool isDark;

  const _DraftPanelHeader({
    required this.workspace,
    required this.composer,
    required this.bounds,
    required this.movable,
    required this.maximized,
    required this.showSizeControls,
    required this.onPinSide,
    required this.onFloat,
    required this.canDock,
    required this.onDock,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final fg = isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155);

    Widget button(
      String id,
      IconData icon,
      String tooltip,
      VoidCallback onPressed, {
      bool isDanger = false,
    }) {
      return IconButton(
        key: Key('draft-panel-$id'),
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints.tightFor(width: 28, height: 28),
        padding: EdgeInsets.zero,
        iconSize: 14,
        color: isDanger ? const Color(0xFFEF4444) : fg,
        hoverColor: isDanger
            ? const Color(0xFFEF4444).withValues(alpha: 0.12)
            : null,
        onPressed: onPressed,
        icon: Icon(icon),
      );
    }

    return GestureDetector(
      key: const Key('draft-panel-header'),
      behavior: HitTestBehavior.opaque,
      // Start from the touch-down point, so the panel follows the finger
      // from the first pixel rather than jumping after the slop.
      dragStartBehavior: DragStartBehavior.down,
      onPanUpdate: movable ? (d) => workspace.moveBy(d.delta, bounds) : null,
      onPanEnd: movable ? (_) => workspace.commitFrame() : null,
      child: MouseRegion(
        cursor: movable ? SystemMouseCursors.move : MouseCursor.defer,
        child: Container(
          height: 40,
          padding: const EdgeInsets.only(left: 12, right: 6),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
            border: Border(
              bottom: BorderSide(
                color: isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFE2E8F0),
              ),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                // Double-tapping the title toggles maximize. Kept off the
                // buttons: a double-tap recogniser over them would hold the
                // gesture arena and delay every single tap.
                child: GestureDetector(
                  key: const Key('draft-panel-title-area'),
                  behavior: HitTestBehavior.opaque,
                  onDoubleTap: showSizeControls
                      ? workspace.toggleMaximized
                      : null,
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFF0D9488,
                          ).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: const Color(
                              0xFF0D9488,
                            ).withValues(alpha: 0.3),
                            width: 0.5,
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.filePenLine,
                              size: 11,
                              color: Color(0xFF0D9488),
                            ),
                            SizedBox(width: 4),
                            Text(
                              'NOTE',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                color: Color(0xFF0D9488),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Obx(
                          () => FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              key: const Key('draft-panel-title'),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Draft:',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: fg,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                DraftNoteTypePicker(
                                  note: composer.noteRx.value,
                                  workspace: workspace,
                                  isDark: isDark,
                                  canEdit: true,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _DraftStatusDot(composer: composer),
                    ],
                  ),
                ),
              ),
              Container(
                width: 1,
                height: 16,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                color: isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFE2E8F0),
              ),
              if (showSizeControls) ...[
                button(
                  'minimize',
                  LucideIcons.minus,
                  'Minimize',
                  workspace.minimize,
                ),
                button(
                  'maximize',
                  maximized ? LucideIcons.minimize2 : LucideIcons.maximize2,
                  maximized ? 'Restore size' : 'Maximize',
                  workspace.toggleMaximized,
                ),
              ],
              if (onPinSide != null)
                button(
                  'pin-side',
                  LucideIcons.panelRight,
                  'Pin beside the chart',
                  onPinSide!,
                ),
              if (onFloat != null)
                button(
                  'float',
                  LucideIcons.pictureInPicture2,
                  'Float over the chart',
                  onFloat!,
                ),
              if (canDock)
                button(
                  'dock',
                  LucideIcons.panelRightClose,
                  'Dock into Notes tab',
                  () {
                    workspace.dockBack();
                    onDock?.call();
                  },
                ),
              button(
                'hide',
                LucideIcons.eyeOff,
                'Hide (keeps the draft open)',
                workspace.hide,
              ),
              button(
                'close',
                LucideIcons.x,
                'Close draft',
                () => confirmCloseDraft(context, workspace),
                isDanger: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The way back to a hidden draft: a chip at the end of the tab strip.
///
/// Draws nothing unless a draft is open and hidden, so the strip is
/// unchanged for everyone else.
class DraftRestoreChip extends StatelessWidget {
  final EncounterDraftWorkspace workspace;

  const DraftRestoreChip({super.key, required this.workspace});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final composer = workspace.composer.value;
      if (composer == null || workspace.dock.value != DraftDock.hidden) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ActionChip(
          key: const Key('draft-restore-chip'),
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          labelPadding: const EdgeInsets.only(left: 4, right: 2),
          avatar: const Icon(
            LucideIcons.filePenLine,
            size: 13,
            color: Color(0xFF0D9488),
          ),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(
                  'Draft: ${draftNoteTitle(composer.noteRx.value)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _DraftStatusDot(composer: composer),
            ],
          ),
          side: const BorderSide(color: Color(0xFF0D9488)),
          tooltip: 'Show the draft',
          onPressed: workspace.show,
        ),
      );
    });
  }
}

/// The collapsed panel: enough to see a draft is open and how safe it is.
class _DraftPill extends StatelessWidget {
  final EncounterDraftWorkspace workspace;
  final ClinicalNoteComposerController composer;

  const _DraftPill({required this.workspace, required this.composer});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? const Color(0xFFE2E8F0) : const Color(0xFF0F172A);

    return Material(
      key: const Key('draft-panel-pill'),
      elevation: 6,
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      shadowColor: Colors.black.withValues(alpha: 0.35),
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: workspace.restore,
        child: Container(
          height: 40,
          padding: const EdgeInsets.only(left: 14, right: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFF0D9488), width: 1.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                LucideIcons.filePenLine,
                size: 14,
                color: Color(0xFF0D9488),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 200),
                child: Obx(
                  () => Text(
                    'Draft: ${draftNoteTitle(composer.noteRx.value)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _DraftStatusDot(composer: composer),
              const SizedBox(width: 4),
              IconButton(
                key: const Key('draft-panel-pill-close'),
                tooltip: 'Close draft',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(
                  width: 28,
                  height: 28,
                ),
                padding: EdgeInsets.zero,
                iconSize: 14,
                color: fg,
                onPressed: () => confirmCloseDraft(context, workspace),
                icon: const Icon(LucideIcons.x),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Save state as a dot: green saved, amber unsaved, red failed, spinner
/// while the server is being told. Never a dialog.
class _DraftStatusDot extends StatelessWidget {
  final ClinicalNoteComposerController composer;

  const _DraftStatusDot({required this.composer});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final status = composer.status.value;
      final label = composer.statusLabel;
      switch (status) {
        case ComposerStatus.saving:
        case ComposerStatus.signing:
          return Tooltip(
            message: label,
            child: const SizedBox(
              width: 10,
              height: 10,
              child: CircularProgressIndicator(strokeWidth: 1.5),
            ),
          );
        case ComposerStatus.idle:
        case ComposerStatus.saved:
        case ComposerStatus.signed:
          return _dot(const Color(0xFF10B981), label.isEmpty ? 'Saved' : label);
        case ComposerStatus.unsaved:
          return _dot(const Color(0xFFF59E0B), label);
        case ComposerStatus.error:
          return _dot(const Color(0xFFEF4444), label);
      }
    });
  }

  Widget _dot(Color color, String label) => Tooltip(
    message: label,
    child: Container(
      key: const Key('draft-panel-status'),
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    ),
  );
}
