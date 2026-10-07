import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../controllers/clinical_note_composer_controller.dart';
import '../../../controllers/encounter_draft_workspace.dart';
import '../../clinical_note_composer.dart';
import '../../structured_note_body.dart';
import '../../../../../design_system/design_system.dart';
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
          style: TextButton.styleFrom(foregroundColor: ctx.colors.dangerStrong),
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
    final colors = context.colors;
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
          color: colors.border,
          alignment: Alignment.center,
          child: Icon(
            LucideIcons.gripVertical,
            size: 12,
            color: colors.textFaint,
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
    final composer = workspace.composer.value;
    if (composer == null) return const SizedBox.shrink();
    // Outside the chart's Scaffold, so the keyboard is this widget's to
    // avoid.
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return Material(
      key: const Key('draft-side-panel'),
      color: context.colors.card,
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
                    right: AppSpacing.lg,
                    bottom: AppSpacing.lg,
                    // Never wider than the body: the title gives way first.
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: (bounds.width - 2 * AppSpacing.lg).clamp(
                          0.0,
                          double.infinity,
                        ),
                      ),
                      child: _DraftPill(workspace: ws, composer: composer),
                    ),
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
    final colors = context.colors;
    final radius = maximized ? BorderRadius.zero : AppRadius.insetAll;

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
            color: colors.card,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(
                  color: focused ? colors.accent : colors.borderStrong,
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
  });

  /// Below this much room for the title (at 100% text), the buttons go on a
  /// line of their own rather than squeeze it.
  static const double _minTitleWidth = 240;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = colors.textBody;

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
        // A full touch target, whatever the platform's density.
        visualDensity: VisualDensity.standard,
        constraints: const BoxConstraints(
          minWidth: AppDimensions.minControlHeight,
          minHeight: AppDimensions.minControlHeight,
        ),
        padding: EdgeInsets.zero,
        iconSize: AppDimensions.iconXs,
        color: isDanger ? colors.danger : fg,
        hoverColor: isDanger ? AppColors.tint(colors.danger) : null,
        onPressed: onPressed,
        icon: Icon(icon),
      );
    }

    final buttons = <Widget>[
      if (showSizeControls) ...[
        button('minimize', LucideIcons.minus, 'Minimize', workspace.minimize),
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
        button('dock', LucideIcons.panelRightClose, 'Dock into Notes tab', () {
          workspace.dockBack();
          onDock?.call();
        }),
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
    ];

    final separator = Container(
      width: 1,
      height: AppDimensions.iconSm,
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      color: colors.border,
    );

    // Double-tapping the title toggles maximize. Kept off the buttons: a
    // double-tap recogniser over them would hold the gesture arena and delay
    // every single tap.
    final titleArea = GestureDetector(
      key: const Key('draft-panel-title-area'),
      behavior: HitTestBehavior.opaque,
      onDoubleTap: showSizeControls ? workspace.toggleMaximized : null,
      child: Row(
        children: [
          AppBadge(
            label: 'NOTE',
            color: colors.accent,
            icon: LucideIcons.filePenLine,
            outlined: true,
          ),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Obx(
              // The picker goes under the label rather than squeeze.
              () => Wrap(
                key: const Key('draft-panel-title'),
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xxs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Draft:',
                    style: AppTypography.label.copyWith(
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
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
          const SizedBox(width: AppSpacing.sm),
          _DraftStatusDot(composer: composer),
        ],
      ),
    );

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
          constraints: const BoxConstraints(
            minHeight: AppDimensions.minControlHeight,
          ),
          padding: const EdgeInsets.only(
            left: AppSpacing.md,
            right: AppSpacing.xsPlus,
          ),
          decoration: BoxDecoration(
            color: colors.inset,
            border: Border(bottom: BorderSide(color: colors.border)),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // A touch platform pads each button out to 48.
              final perButton =
                  Theme.of(context).materialTapTargetSize ==
                      MaterialTapTargetSize.padded
                  ? kMinInteractiveDimension
                  : AppDimensions.minControlHeight;
              final buttonsWidth =
                  buttons.length * perButton + 1 + 2 * AppSpacing.xs;
              final stacked =
                  constraints.maxWidth - buttonsWidth <
                  AppDimensions.scaled(context, _minTitleWidth);
              if (stacked) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: titleArea,
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: buttons,
                      ),
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: titleArea),
                  separator,
                  ...buttons,
                ],
              );
            },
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
      final colors = context.colors;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: ActionChip(
          key: const Key('draft-restore-chip'),
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xsPlus),
          labelPadding: const EdgeInsets.only(
            left: AppSpacing.xs,
            right: AppSpacing.xxs,
          ),
          avatar: Icon(
            LucideIcons.filePenLine,
            size: AppDimensions.iconXs,
            color: colors.accent,
          ),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: AppDimensions.scaled(context, 160),
                  ),
                  child: Text(
                    'Draft: ${draftNoteTitle(composer.noteRx.value)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xsPlus),
              _DraftStatusDot(composer: composer),
            ],
          ),
          side: BorderSide(color: colors.accent),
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
    final colors = context.colors;
    final fg = colors.textPrimary;
    const shape = BorderRadius.all(Radius.circular(AppRadius.pill));

    return Material(
      key: const Key('draft-panel-pill'),
      elevation: 6,
      color: colors.card,
      borderRadius: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: workspace.restore,
        child: Container(
          constraints: const BoxConstraints(
            minHeight: AppDimensions.minControlHeight,
          ),
          padding: const EdgeInsets.only(
            left: AppSpacing.mdPlus,
            right: AppSpacing.xsPlus,
          ),
          decoration: BoxDecoration(
            borderRadius: shape,
            border: Border.all(color: colors.accent, width: 1.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.filePenLine,
                size: AppDimensions.iconXs,
                color: colors.accent,
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: AppDimensions.scaled(context, 200),
                  ),
                  child: Obx(
                    () => Text(
                      'Draft: ${draftNoteTitle(composer.noteRx.value)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.label.copyWith(
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              _DraftStatusDot(composer: composer),
              const SizedBox(width: AppSpacing.xs),
              IconButton(
                key: const Key('draft-panel-pill-close'),
                tooltip: 'Close draft',
                visualDensity: VisualDensity.standard,
                constraints: const BoxConstraints(
                  minWidth: AppDimensions.minControlHeight,
                  minHeight: AppDimensions.minControlHeight,
                ),
                padding: EdgeInsets.zero,
                iconSize: AppDimensions.iconXs,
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
    final colors = context.colors;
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
          return _dot(colors.success, label.isEmpty ? 'Saved' : label);
        case ComposerStatus.unsaved:
          return _dot(colors.warning, label);
        case ComposerStatus.error:
          return _dot(colors.danger, label);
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
