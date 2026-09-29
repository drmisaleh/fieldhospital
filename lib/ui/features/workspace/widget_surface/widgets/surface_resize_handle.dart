import 'package:flutter/material.dart';
import '../../../../../app/theme/app_theme.dart';

/// A grab bar on the edge of a card that changes its span.
///
/// The whole design of this widget is one decision: **the preview lives in this
/// widget's own `State`, and the controller is called exactly once, on release.**
///
/// Three problems that solves at the same time:
///
///  - No layout state is mutated during a frame in which layout is being
///    computed, which is what `.agents/AGENTS.md` forbids and what
///    `tab_strip.dart:216` records the crash for.
///  - No rebuild storm: a drag across four columns is four repaints of a band,
///    not four repacks of the whole surface and four debounced writes.
///  - The card does not reflow out from under the finger mid-drag. A card that
///    jumped to its new width at the moment the pointer crossed a boundary would
///    take the handle with it.
class SurfaceResizeHandle extends StatefulWidget {
  final Axis axis;

  /// Pixels per unit of span — a column's width, or the row unit.
  final double unit;

  final int span;
  final int minSpan;
  final int maxSpan;

  /// Denominator for the badge: 12 of 12 columns, or nothing for rows.
  final int? outOf;

  /// Called once, on release, with the span the clinician let go on.
  final ValueChanged<int> onCommit;

  const SurfaceResizeHandle({
    super.key,
    required this.axis,
    required this.unit,
    required this.span,
    required this.minSpan,
    required this.maxSpan,
    required this.onCommit,
    this.outOf,
  });

  @override
  State<SurfaceResizeHandle> createState() => _SurfaceResizeHandleState();
}

class _SurfaceResizeHandleState extends State<SurfaceResizeHandle> {
  double _delta = 0;
  bool _dragging = false;

  int get _preview {
    if (!_dragging || widget.unit <= 0) return widget.span;
    final moved = (_delta / widget.unit).round();
    return (widget.span + moved).clamp(widget.minSpan, widget.maxSpan);
  }

  void _start() => setState(() {
        _dragging = true;
        _delta = 0;
      });

  void _update(double primaryDelta) => setState(() => _delta += primaryDelta);

  void _end() {
    final committed = _preview;
    setState(() {
      _dragging = false;
      _delta = 0;
    });
    // Only when it actually changed: releasing without moving must not count as
    // an edit, or merely touching a handle would save a layout.
    if (committed != widget.span) widget.onCommit(committed);
  }

  @override
  Widget build(BuildContext context) {
    const accent = AppTheme.action;
    final horizontal = widget.axis == Axis.horizontal;
    final atLimit = _dragging &&
        (_preview == widget.minSpan || _preview == widget.maxSpan);

    final grip = Container(
      width: horizontal ? 10 : 36,
      height: horizontal ? 36 : 10,
      decoration: BoxDecoration(
        color: _dragging
            ? accent
            : accent.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(5),
      ),
    );

    final badge = !_dragging
        ? const SizedBox.shrink()
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              // Says so at the limit, rather than just refusing to move further
              // and leaving the clinician pushing against nothing.
              color: atLimit ? const Color(0xFFB45309) : accent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              widget.outOf == null ? '$_preview' : '$_preview/${widget.outOf}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          );

    return MouseRegion(
      cursor: horizontal
          ? SystemMouseCursors.resizeLeftRight
          : SystemMouseCursors.resizeUpDown,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: horizontal ? (_) => _start() : null,
        onHorizontalDragUpdate:
            horizontal ? (d) => _update(d.delta.dx) : null,
        onHorizontalDragEnd: horizontal ? (_) => _end() : null,
        onHorizontalDragCancel: horizontal ? _end : null,
        onVerticalDragStart: horizontal ? null : (_) => _start(),
        onVerticalDragUpdate: horizontal ? null : (d) => _update(d.delta.dy),
        onVerticalDragEnd: horizontal ? null : (_) => _end(),
        onVerticalDragCancel: horizontal ? null : _end,
        child: Tooltip(
          message: horizontal ? 'Drag to change width' : 'Drag to change height',
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: horizontal
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [badge, const SizedBox(width: 2), grip],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [badge, const SizedBox(height: 2), grip],
                  ),
          ),
        ),
      ),
    );
  }
}
