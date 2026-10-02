import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../../data/models/surface_layout.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../controllers/surface_layout_controller.dart';
import '../models/surface_grid_packing.dart';
import '../models/surface_widget.dart';
import 'surface_widget_frame.dart';
import '../../../../../app/theme/app_theme.dart';

/// Whether the signed-in user may see [meta].
///
/// Denies while the permission matrix has not loaded, matching
/// `AuthController.can`. That would blank a surface at startup if everything on
/// it were gated, which is why a surface's pinned widget is expected to be
/// ungated — see docs/customisable-widget-surfaces-design.md §5.7.
///
/// Filtering happens here, at render time, and is never written back to the
/// saved layout: a card removed because a permission went away comes back when
/// the permission does.
bool surfaceWidgetIsPermitted(SurfaceWidgetMeta meta) {
  if (!meta.isGated) return true;
  if (!Get.isRegistered<AuthController>()) return false;
  final auth = Get.find<AuthController>();
  final single = meta.permission;
  if (single != null && !auth.can(single)) return false;
  if (meta.anyPermission.isNotEmpty && !auth.canAny(meta.anyPermission)) {
    return false;
  }
  return true;
}

/// Lays a surface's widgets out on a twelve-column grid.
///
/// Given a [controller] it also offers edit mode — drag to reorder, remove — and
/// reports back the number of columns it is rendering at, which is what decides
/// whether editing is offered at all. Without one it is purely read-only, which
/// is how a test or a fixed surface can use it.
///
/// It owns no scrolling, no outer padding and no width cap. The page it sits in
/// owns those, and the width it is handed is simply its `LayoutBuilder` input —
/// see §5.5 of the design doc.
class SurfaceGrid<A> extends StatefulWidget {
  final SurfaceRegistry<A> registry;

  /// What the surface hands its widget bodies.
  final A args;

  /// The arrangement to render, in reading order.
  final List<SurfacePlacement> placements;

  /// Supplies edit mode and receives the measured column count. Null for a
  /// surface that is only ever read.
  final SurfaceLayoutController? controller;

  /// Vertical and horizontal gap between cards. 16 matches what the encounter
  /// chart used before this grid existed.
  final double gutter;

  /// Overridable so a widget test can assert on gating without standing up an
  /// `AuthController`.
  final bool Function(SurfaceWidgetMeta meta) isPermitted;

  const SurfaceGrid({
    super.key,
    required this.registry,
    required this.args,
    required this.placements,
    this.controller,
    this.gutter = 16.0,
    this.isPermitted = surfaceWidgetIsPermitted,
  });

  @override
  State<SurfaceGrid<A>> createState() => _SurfaceGridState<A>();
}

class _SurfaceGridState<A> extends State<SurfaceGrid<A>> {
  /// Packing is memoised because it runs on every build of a tab whose parent
  /// rebuilds on each vitals, orders and administrations tick, and none of those
  /// change the arrangement.
  List<SurfaceRow>? _rows;
  int? _rowsColumns;
  List<SurfacePlacement>? _rowsSource;

  List<SurfaceRow> _packed(List<SurfacePlacement> visible, int columns) {
    if (_rows != null &&
        _rowsColumns == columns &&
        _rowsSource != null &&
        _sameOrder(_rowsSource!, visible)) {
      return _rows!;
    }
    final rows = packRows(visible, columns);
    _rows = rows;
    _rowsColumns = columns;
    _rowsSource = visible;
    return rows;
  }

  static bool _sameOrder(
      List<SurfacePlacement> a, List<SurfacePlacement> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].placementKey != b[i].placementKey ||
          a[i].colSpan != b[i].colSpan ||
          a[i].rowSpan != b[i].rowSpan) {
        return false;
      }
    }
    return true;
  }

  /// Drops placements that name nothing, that the user may not see, or that have
  /// nothing to show — so the grid never allocates a slot for an empty card.
  List<SurfacePlacement> _visible() {
    final out = <SurfacePlacement>[];
    for (final placement in widget.placements) {
      final w = widget.registry.byId(placement.widgetId);
      if (w == null) continue;
      if (!widget.isPermitted(w)) continue;
      if (w.visibleWhen != null && !w.visibleWhen!(widget.args)) continue;
      out.add(placement);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    if (controller == null) {
      return _content(editing: false, highlightedKey: null);
    }

    // The observables are read **here**, in the Obx builder, and handed down as
    // plain values. Both halves of that matter, and getting either wrong looks
    // exactly like the grid ignoring edit mode:
    //
    //  - Reading them further down, in `_buildCard`, subscribes nothing. The
    //    caller's `Obx` tracks only what its own builder touches, so flipping
    //    `editMode` rebuilt no grid at all — it took an unrelated change to
    //    `layout` (a reorder) or a tab switch to make the frames appear.
    //  - Reading them inside `LayoutBuilder.builder` would not help either, even
    //    under an `Obx`: that callback runs during layout, long after the `Obx`
    //    builder returned and stopped listening.
    return Obx(() => _content(
          editing: controller.editMode.value,
          highlightedKey: controller.highlightedPlacementKey.value,
        ));
  }

  Widget _content({required bool editing, required String? highlightedKey}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = AppBreakpoints.columnsFor(constraints.maxWidth);
        _reportColumns(columns);
        final visible = _visible();
        final rows = _packed(visible, columns);
        if (rows.isEmpty) return const SizedBox.shrink();

        final columnWidth =
            (constraints.maxWidth - widget.gutter * (columns - 1)) / columns;
        final children = <Widget>[];
        for (var i = 0; i < rows.length; i++) {
          if (i > 0) children.add(SizedBox(height: widget.gutter));
          children.add(_buildRow(
            rows[i],
            columns,
            columnWidth,
            editing: editing,
            highlightedKey: highlightedKey,
          ));
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        );
      },
    );
  }

  /// Tells the controller what width the surface actually got.
  ///
  /// Post-frame, never during layout: the column count is observed, and setting
  /// an observable while the frame that measured it is still building is what
  /// .agents/AGENTS.md forbids.
  void _reportColumns(int columns) {
    final controller = widget.controller;
    if (controller == null || controller.columnCount.value == columns) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      controller.reportColumnCount(columns);
    });
  }

  Widget _buildRow(
    SurfaceRow row,
    int columns,
    double columnWidth, {
    required bool editing,
    required String? highlightedKey,
  }) {
    final cells = <Widget>[];
    for (var i = 0; i < row.placements.length; i++) {
      if (i > 0) cells.add(SizedBox(width: widget.gutter));
      final placement = row.placements[i];
      cells.add(
        Expanded(
          flex: placement.colSpan,
          child: _buildCard(
            placement,
            columns,
            columnWidth,
            editing: editing,
            highlighted: highlightedKey == placement.placementKey,
          ),
        ),
      );
    }
    if (row.slack > 0) {
      final controller = widget.controller;
      cells.add(
        Expanded(
          flex: row.slack,
          // In read mode the gap is simply empty. In edit mode it is the
          // affordance for "put it here, on this row" — without it, getting a
          // card onto a row that has space means dropping it on a neighbour and
          // hoping the insert lands where you wanted.
          child: editing && controller != null
              ? _SlackDropZone(
                  onDropped: (draggedKey) => _onDroppedAfter(
                    controller,
                    draggedKey,
                    row.placements.last.placementKey,
                  ),
                )
              : const SizedBox.shrink(),
        ),
      );
    }

    // Cards on a row keep their own heights rather than being stretched to
    // match, which is also what the tab did before this grid existed.
    //
    // IntrinsicHeight would square them up, and was tried. It cannot be used
    // here: it measures its children, and a `LayoutBuilder` refuses to be
    // measured ("LayoutBuilder does not support returning intrinsic
    // dimensions"). `clinical_status` contains one today and any future widget
    // may. That crash would depend on which widgets a clinician had chosen to
    // put side by side — a runtime condition, in a chart, discovered on a ward.
    // A row of unequal card heights is a much smaller price.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: cells,
    );
  }

  Widget _buildCard(
    SurfacePlacement placement,
    int columns,
    double columnWidth, {
    required bool editing,
    required bool highlighted,
  }) {
    final w = widget.registry.byId(placement.widgetId)!;
    final body = w.build(context, widget.args);
    // The row unit grows with the user's text size, so a body clamped to its
    // rowSpan still fits its text.
    final height =
        placement.rowSpan * AppDimensions.scaled(context, kSurfaceRowUnit);

    // Exactly rowSpan tall when the widget asks for it, and at least that tall
    // otherwise.
    //
    // A bare SizedBox rather than one wrapping a scroll view, which is what this
    // was first: a scroll view hands its child unbounded height again, so a body
    // that asked to be given a height still did not get one — and a body asks
    // precisely because it uses Expanded or spaceBetween, which need one. A body
    // whose content may exceed its height wraps itself; the grid has no way to
    // know whether scrolling a given card makes sense.
    final sized = w.clampToRowSpan
        ? SizedBox(height: height, child: body)
        : ConstrainedBox(
            constraints: BoxConstraints(minHeight: height),
            child: body,
          );

    final controller = widget.controller;

    // A key per placement so that reordering moves this subtree rather than
    // rebuilding it — which matters because the bodies are expensive and some
    // hold their own tab state.
    return KeyedSubtree(
      key: ValueKey('surface_card_${placement.placementKey}'),
      child: _maybeHighlight(
        highlighted,
        placement.placementKey,
        editing && controller != null
          ? SurfaceWidgetFrame(
              meta: w,
              placement: placement,
              columns: columns,
              width: placement.colSpan * columnWidth,
              columnWidth: columnWidth,
              onDropped: (draggedKey) =>
                  _onDropped(controller, draggedKey, placement.placementKey),
              onRemove: w.removable
                  ? () => _onRemove(controller, placement.placementKey)
                  : null,
              // A pinned card owns its whole row, so its width is not on offer.
              // Its height still is: how much of an allergy list is shown at a
              // glance is a reasonable thing to want more of.
              onColSpan: w.pinnedFirst
                  ? null
                  : (span) => _onSpan(controller, placement.placementKey,
                      colSpan: span),
              onRowSpan: (span) => _onSpan(
                  controller, placement.placementKey, rowSpan: span),
              child: sized,
            )
          : sized,
      ),
    );
  }

  /// Rings a card that has just been added, and scrolls it into view.
  ///
  /// A card appended to the bottom of a surface several screens tall is one the
  /// clinician does not find. The ring fades on the controller's own timer: a
  /// highlight that stays on stops meaning anything.
  Widget _maybeHighlight(bool on, String placementKey, Widget child) {
    if (!on) return child;
    return _HighlightedCard(
      key: ValueKey('surface_highlight_$placementKey'),
      child: child,
    );
  }

  /// Resolves both keys against the live arrangement rather than against the
  /// packed rows: packing drops hidden and unpermitted cards, so an index taken
  /// from a row would move the wrong widget.
  void _onDropped(
    SurfaceLayoutController controller,
    String draggedKey,
    String targetKey,
  ) {
    final layout = controller.layout.value;
    final from = layout.indexOfPlacement(draggedKey);
    final to = layout.indexOfPlacement(targetKey);
    if (from < 0 || to < 0) return;
    controller.move(from, to);
  }

  /// Drops [draggedKey] immediately after [afterKey].
  void _onDroppedAfter(
    SurfaceLayoutController controller,
    String draggedKey,
    String afterKey,
  ) {
    final layout = controller.layout.value;
    final from = layout.indexOfPlacement(draggedKey);
    final after = layout.indexOfPlacement(afterKey);
    if (from < 0 || after < 0) return;
    controller.move(from, after + 1);
  }

  void _onSpan(
    SurfaceLayoutController controller,
    String key, {
    int? colSpan,
    int? rowSpan,
  }) {
    final at = controller.layout.value.indexOfPlacement(key);
    if (at < 0) return;
    if (colSpan != null) controller.setColSpan(at, colSpan);
    if (rowSpan != null) controller.setRowSpan(at, rowSpan);
  }

  void _onRemove(SurfaceLayoutController controller, String key) {
    final at = controller.layout.value.indexOfPlacement(key);
    if (at < 0) return;
    controller.remove(at);
  }
}

/// The dashed gap at the end of a part-filled row.
class _SlackDropZone extends StatelessWidget {
  final ValueChanged<String> onDropped;

  const _SlackDropZone({required this.onDropped});

  @override
  Widget build(BuildContext context) {
    const accent = AppTheme.action;
    return DragTarget<String>(
      onAcceptWithDetails: (d) => onDropped(d.data),
      builder: (context, candidate, rejected) {
        final active = candidate.isNotEmpty;
        return Container(
          height: kSurfaceRowUnit,
          margin: const EdgeInsets.only(left: 16),
          decoration: BoxDecoration(
            color: active ? accent.withValues(alpha: 0.12) : null,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: accent.withValues(alpha: active ? 0.7 : 0.25),
              width: active ? 2 : 1,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            active ? 'Drop here' : 'Space',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: accent.withValues(alpha: active ? 1 : 0.6),
            ),
          ),
        );
      },
    );
  }
}

/// Draws attention to a card, once, and gets it on screen.
class _HighlightedCard extends StatefulWidget {
  final Widget child;

  const _HighlightedCard({super.key, required this.child});

  @override
  State<_HighlightedCard> createState() => _HighlightedCardState();
}

class _HighlightedCardState extends State<_HighlightedCard> {
  @override
  void initState() {
    super.initState();
    // Post-frame: this card has only just been laid out, and there is nothing to
    // scroll to until it has been.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = context.findRenderObject();
      if (box == null) return;
      Scrollable.ensureVisible(
        context,
        alignment: 0.2,
        duration: const Duration(milliseconds: 300),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.action, width: 2),
      ),
      child: widget.child,
    );
  }
}
