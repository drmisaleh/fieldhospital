import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/theme/app_theme.dart';
import 'app_buttons.dart';

/// The strokes drawn on an [AppSignaturePad], and the image they make.
class AppSignaturePadController extends ChangeNotifier {
  final List<List<Offset>> _strokes = [];

  /// The pad's size when last laid out: what [toPng] draws to.
  Size _size = Size.zero;

  bool get isEmpty => _strokes.every((s) => s.isEmpty);
  bool get isNotEmpty => !isEmpty;

  /// The strokes, each a list of points in the pad's own coordinates.
  List<List<Offset>> get strokes => [
    for (final s in _strokes) List.unmodifiable(s),
  ];

  void _begin(Offset point) {
    _strokes.add([point]);
    notifyListeners();
  }

  void _extend(Offset point) {
    if (_strokes.isEmpty) return;
    _strokes.last.add(point);
    notifyListeners();
  }

  /// Takes back the last stroke.
  void undo() {
    if (_strokes.isEmpty) return;
    _strokes.removeLast();
    notifyListeners();
  }

  void clear() {
    if (_strokes.isEmpty) return;
    _strokes.clear();
    notifyListeners();
  }

  /// The signature as a PNG, dark ink on a light ground whatever the theme,
  /// so it reads the same on a printed form and in a dark chart. Null when
  /// nothing was drawn.
  Future<Uint8List?> toPng({double pixelRatio = 3}) async {
    if (isEmpty || _size.isEmpty) return null;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(pixelRatio);
    canvas.drawRect(Offset.zero & _size, Paint()..color = AppPalette.slate50);
    _SignaturePainter.paintStrokes(canvas, _strokes, AppPalette.ink);
    final image = await recorder.endRecording().toImage(
      (_size.width * pixelRatio).ceil(),
      (_size.height * pixelRatio).ceil(),
    );
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }
}

/// A box to sign in with a finger or a stylus, with Undo and Clear.
///
/// The drawing area keeps [AppDimensions.signaturePadHeight] at every text
/// size; the label, hint and buttons around it wrap. A stroke that starts
/// on the pad belongs to the pad, so signing inside a scrolling dialog
/// does not scroll it.
class AppSignaturePad extends StatefulWidget {
  final AppSignaturePadController controller;

  /// Who signs here, e.g. "Patient".
  final String label;

  /// Shown under the label: who this is, or what they are signing to.
  final String? helper;

  /// Shown in the empty pad.
  final String hint;
  final bool enabled;

  /// Shown under the pad in the error colour.
  final String? errorText;

  const AppSignaturePad({
    super.key,
    required this.controller,
    required this.label,
    this.helper,
    this.hint = 'Sign here',
    this.enabled = true,
    this.errorText,
  });

  @override
  State<AppSignaturePad> createState() => _AppSignaturePadState();
}

class _AppSignaturePadState extends State<AppSignaturePad> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(AppSignaturePad old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final controller = widget.controller;
    final error = widget.errorText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.label, style: context.text.label),
        if (widget.helper != null) ...[
          const SizedBox(height: AppSpacing.xxs),
          Text(widget.helper!, style: context.text.helper),
        ],
        const SizedBox(height: AppSpacing.xs),
        SizedBox(
          height: AppDimensions.signaturePadHeight,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.biggest;
              controller._size = size;
              Offset clamp(Offset p) => Offset(
                p.dx.clamp(0, size.width),
                p.dy.clamp(0, size.height),
              );
              return Semantics(
                label: '${widget.label}: signature pad',
                value: controller.isEmpty ? 'Empty' : 'Signed',
                child: RawGestureDetector(
                  gestures: widget.enabled
                      ? {
                          _EagerPanGestureRecognizer:
                              GestureRecognizerFactoryWithHandlers<
                                _EagerPanGestureRecognizer
                              >(_EagerPanGestureRecognizer.new, (r) {
                                r.onStart = (d) =>
                                    controller._begin(clamp(d.localPosition));
                                r.onUpdate = (d) =>
                                    controller._extend(clamp(d.localPosition));
                              }),
                        }
                      : const {},
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: widget.enabled ? colors.card : colors.inset,
                      borderRadius: AppRadius.insetAll,
                      border: Border.all(
                        color: error != null
                            ? colors.danger
                            : colors.borderStrong,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: AppRadius.insetAll,
                      child: CustomPaint(
                        painter: _SignaturePainter(
                          strokes: controller._strokes,
                          ink: colors.textPrimary,
                          baseline: colors.border,
                          revision: controller._strokes.fold<int>(
                            controller._strokes.length,
                            (n, s) => n + s.length,
                          ),
                        ),
                        child: controller.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: AppInsets.cardDense,
                                  child: Text(
                                    widget.hint,
                                    textAlign: TextAlign.center,
                                    style: context.text.body.copyWith(
                                      color: colors.textFaint,
                                    ),
                                  ),
                                ),
                              )
                            : const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(error, style: context.text.error),
        ],
        Wrap(
          spacing: AppSpacing.xs,
          children: [
            TextButton.icon(
              style: AppButtonStyles.dense(),
              onPressed: widget.enabled && controller.isNotEmpty
                  ? controller.undo
                  : null,
              icon: const Icon(LucideIcons.undo2, size: AppDimensions.iconSm),
              label: const Text('Undo'),
            ),
            TextButton.icon(
              style: AppButtonStyles.dense(),
              onPressed: widget.enabled && controller.isNotEmpty
                  ? controller.clear
                  : null,
              icon: const Icon(LucideIcons.eraser, size: AppDimensions.iconSm),
              label: const Text('Clear'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Takes the pointer as soon as it lands, so a scrollable around the pad
/// never gets the stroke.
class _EagerPanGestureRecognizer extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _SignaturePainter extends CustomPainter {
  final List<List<Offset>> strokes;
  final Color ink;
  final Color baseline;

  /// Changes whenever a point is added or a stroke removed.
  final int revision;

  _SignaturePainter({
    required this.strokes,
    required this.ink,
    required this.baseline,
    required this.revision,
  });

  static const _strokeWidth = 2.5;

  static void paintStrokes(
    Canvas canvas,
    List<List<Offset>> strokes,
    Color ink,
  ) {
    final line = Paint()
      ..color = ink
      ..strokeWidth = _strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final dot = Paint()..color = ink;
    for (final stroke in strokes) {
      if (stroke.isEmpty) continue;
      if (stroke.length == 1) {
        canvas.drawCircle(stroke.first, _strokeWidth / 2, dot);
        continue;
      }
      final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
      for (final p in stroke.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, line);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    // The line to sign on, a quarter of the way up.
    final y = size.height * 0.75;
    canvas.drawLine(
      Offset(AppSpacing.lg, y),
      Offset(size.width - AppSpacing.lg, y),
      Paint()
        ..color = baseline
        ..strokeWidth = 1,
    );
    paintStrokes(canvas, strokes, ink);
  }

  @override
  bool shouldRepaint(_SignaturePainter old) =>
      old.revision != revision || old.ink != ink || old.baseline != baseline;
}
