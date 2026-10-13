import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/surface_layout.dart';
import '../models/surface_widget.dart';
import 'surface_resize_handle.dart';
import '../../../../../app/theme/app_theme.dart';

/// A card in edit mode: pick it up, drop it somewhere else, take it off.
///
/// Plain [Draggable]/[DragTarget] rather than any `Reorderable*`, following
/// `tab_strip.dart:216` — the reorderable builds its items during layout and
/// mutates the list from inside that pass, which with Get rebuilding
/// synchronously produced "A _RenderLayoutBuilder was mutated in
/// _RenderLayoutBuilder.performLayout" on every drag. These widgets never take
/// over layout, so the failure mode does not exist. A drop also fires from the
/// gesture arena after layout, which is what keeps the controller mutation legal.
class SurfaceWidgetFrame extends StatelessWidget {
  final SurfaceWidgetMeta meta;
  final SurfacePlacement placement;

  /// The widget's own content. Not rendered in the drag feedback — see [_chip].
  final Widget child;

  /// Columns the surface is rendering at, for the span badge.
  final int columns;

  /// Approximate rendered width, so the drag chip is the size of the thing being
  /// moved rather than an arbitrary rectangle.
  final double width;

  /// Pixels one column is worth, so a resize drag can be read in columns.
  final double columnWidth;

  /// Commits a new column span. Null for a card whose width is not the
  /// clinician's to change.
  final ValueChanged<int>? onColSpan;

  /// Commits a new row span.
  final ValueChanged<int>? onRowSpan;

  /// Another placement was dropped on this one.
  final ValueChanged<String> onDropped;

  final VoidCallback? onRemove;

  const SurfaceWidgetFrame({
    super.key,
    required this.meta,
    required this.placement,
    required this.child,
    required this.columns,
    required this.width,
    required this.columnWidth,
    required this.onDropped,
    this.onRemove,
    this.onColSpan,
    this.onRowSpan,
  });

  /// What follows the pointer.
  ///
  /// **Never the card's content.** Feedback is built in the [Overlay], a
  /// different subtree with no `PatientScope` ancestor — the encounter bodies
  /// read one during build, so rendering one there would fail, or worse resolve
  /// to a different patient's session. See §5.4 of
  /// docs/customisable-widget-surfaces-design.md. Dragging a 700-pixel vitals
  /// card would also be worse to use than dragging a label.
  Widget _chip(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      child: Opacity(
        opacity: 0.9,
        child: Container(
          width: width.clamp(160.0, 420.0),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF334155) : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppTheme.action, width: 1.5),
            boxShadow: const [
              BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4)),
            ],
          ),
          child: Row(
            children: [
              Icon(meta.icon, size: 16, color: AppTheme.action),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  meta.title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const accent = AppTheme.action;
    // A pinned card cannot be moved and cannot be taken off, so it gets no
    // handle at all rather than a handle that refuses.
    final movable = !meta.pinnedFirst;

    final framed = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: movable ? accent.withValues(alpha: 0.55) : const Color(0x3394A3B8),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _header(context, isDark: isDark, accent: accent, movable: movable),
          // Without this, tapping a chip inside a card navigates away in the
          // middle of rearranging it.
          //
          // Not Flexible: a surface grows down the page, so this Column's height
          // is unbounded and a flex child would have nothing to divide up.
          IgnorePointer(child: child),
        ],
      ),
    );

    final target = DragTarget<String>(
      onWillAcceptWithDetails: (d) => d.data != placement.placementKey,
      onAcceptWithDetails: (d) => onDropped(d.data),
      builder: (context, candidate, rejected) {
        return Stack(
          children: [
            framed,
            if (onColSpan != null)
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                child: Center(
                  child: SurfaceResizeHandle(
                    key: ValueKey('surface_width_${placement.placementKey}'),
                    axis: Axis.horizontal,
                    unit: columnWidth,
                    span: placement.colSpan,
                    minSpan: meta.minColSpan,
                    maxSpan: meta.maxColSpan,
                    outOf: columns,
                    onCommit: onColSpan!,
                  ),
                ),
              ),
            if (onRowSpan != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Center(
                  child: SurfaceResizeHandle(
                    key: ValueKey('surface_height_${placement.placementKey}'),
                    axis: Axis.vertical,
                    // A row is taller at a larger text size (surface_grid).
                    unit: AppDimensions.scaled(context, kSurfaceRowUnit),
                    span: placement.rowSpan,
                    minSpan: meta.minRowSpan,
                    maxSpan: meta.maxRowSpan,
                    onCommit: onRowSpan!,
                  ),
                ),
              ),
            if (candidate.isNotEmpty)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  width: 3,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
          ],
        );
      },
    );

    if (!movable) return target;

    return Draggable<String>(
      data: placement.placementKey,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: _chip(context),
      childWhenDragging: Opacity(opacity: 0.3, child: framed),
      child: target,
    );
  }

  Widget _header(
    BuildContext context, {
    required bool isDark,
    required Color accent,
    required bool movable,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isDark
            ? accent.withValues(alpha: 0.16)
            : accent.withValues(alpha: 0.07),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(13)),
      ),
      child: Row(
        children: [
          if (movable)
            MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: Tooltip(
                message: 'Drag to move',
                child: Icon(LucideIcons.gripHorizontal, size: 15, color: accent),
              ),
            )
          else
            Tooltip(
              message: 'Always shown here — safety critical',
              child: Icon(LucideIcons.lock, size: 14, color: Colors.grey[500]),
            ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              meta.title,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: movable ? accent : Colors.grey[600],
              ),
            ),
          ),
          const SizedBox(width: 8),
          // The span in the units the clinician is dragging in, not pixels.
          // "2/8" alone was cryptic; the tooltip and a screen reader say it.
          Tooltip(
            message: 'Width: ${placement.colSpan.clamp(1, columns)} of $columns columns',
            excludeFromSemantics: true,
            child: Semantics(
              label: 'Width: ${placement.colSpan.clamp(1, columns)} of $columns columns',
              excludeSemantics: true,
              child: Text(
                '${placement.colSpan.clamp(1, columns)}/$columns',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Colors.grey[isDark ? 400 : 600],
                ),
              ),
            ),
          ),
          const Spacer(),
          if (onRemove != null)
            IconButton(
              key: ValueKey('surface_remove_${placement.placementKey}'),
              tooltip: 'Remove ${meta.title}',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              icon: Icon(LucideIcons.x, size: 14, color: Colors.grey[600]),
              onPressed: onRemove,
            ),
        ],
      ),
    );
  }
}
