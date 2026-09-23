import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../../app/theme/app_breakpoints.dart';
import '../../../../../data/models/surface_layout.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../controllers/surface_layout_controller.dart';
import '../models/surface_grid_packing.dart';
import '../models/surface_widget.dart';
import 'surface_widget_frame.dart';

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
          children.add(_buildRow(rows[i], columns, columnWidth));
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

  Widget _buildRow(SurfaceRow row, int columns, double columnWidth) {
    final cells = <Widget>[];
    for (var i = 0; i < row.placements.length; i++) {
      if (i > 0) cells.add(SizedBox(width: widget.gutter));
      final placement = row.placements[i];
      cells.add(
        Expanded(
          flex: placement.colSpan,
          child: _buildCard(placement, columns, columnWidth),
        ),
      );
    }
    if (row.slack > 0) cells.add(Spacer(flex: row.slack));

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
      SurfacePlacement placement, int columns, double columnWidth) {
    final w = widget.registry.byId(placement.widgetId)!;
    final body = w.build(context, widget.args);
    final height = placement.rowSpan * kSurfaceRowUnit;

    final sized = w.clampToRowSpan
        ? SizedBox(
            height: height,
            child: SingleChildScrollView(child: body),
          )
        : ConstrainedBox(
            constraints: BoxConstraints(minHeight: height),
            child: body,
          );

    final controller = widget.controller;
    final editing = controller != null && controller.editMode.value;

    // A key per placement so that reordering moves this subtree rather than
    // rebuilding it — which matters because the bodies are expensive and some
    // hold their own tab state.
    return KeyedSubtree(
      key: ValueKey('surface_card_${placement.placementKey}'),
      child: editing
          ? SurfaceWidgetFrame(
              meta: w,
              placement: placement,
              columns: columns,
              width: placement.colSpan * columnWidth,
              onDropped: (draggedKey) =>
                  _onDropped(controller, draggedKey, placement.placementKey),
              onRemove: w.removable
                  ? () => _onRemove(controller, placement.placementKey)
                  : null,
              child: sized,
            )
          : sized,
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

  void _onRemove(SurfaceLayoutController controller, String key) {
    final at = controller.layout.value.indexOfPlacement(key);
    if (at < 0) return;
    controller.remove(at);
  }
}
