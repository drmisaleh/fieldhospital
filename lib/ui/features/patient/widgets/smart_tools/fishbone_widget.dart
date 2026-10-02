/// Draws a stored fishbone on screen.
///
/// The values come from the fence body in the note, never from the
/// laboratory: this is a picture of what was inserted, and stays that way
/// after signing. The geometry is [FishboneLayout], shared with the PDF.
library;

import 'package:flutter/material.dart';

import '../../../../../data/models/lab_models.dart';
import '../../../../../data/models/smart_tools/fishbone.dart';

class FishboneWidget extends StatelessWidget {
  final Fishbone fishbone;

  /// The narrative's text style; values are set from it so the diagram
  /// matches the note around it.
  final TextStyle base;

  const FishboneWidget({super.key, required this.fishbone, required this.base});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final layout = fishbone.kind.layout;
    final textScaler = MediaQuery.textScalerOf(context);
    final f = _FishbonePainter.factorOf(textScaler);
    return Semantics(
      label: fishbone.describe(),
      child: ExcludeSemantics(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            border: Border.all(color: theme.dividerColor),
            borderRadius: BorderRadius.circular(4),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: CustomPaint(
              size: Size(layout.width * f, layout.height * f),
              painter: _FishbonePainter(
                fishbone: fishbone,
                layout: layout,
                value: base.copyWith(
                  fontSize: (base.fontSize ?? 14) * 0.95,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
                label: base.copyWith(
                  fontSize: (base.fontSize ?? 14) * 0.7,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                line: theme.colorScheme.outline,
                abnormal: LabResultFlag.abnormal.color,
                critical: theme.colorScheme.error,
                textScaler: textScaler,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FishbonePainter extends CustomPainter {
  final Fishbone fishbone;
  final FishboneLayout layout;
  final TextStyle value;
  final TextStyle label;
  final Color line;
  final Color abnormal;
  final Color critical;
  final TextScaler textScaler;

  _FishbonePainter({
    required this.fishbone,
    required this.layout,
    required this.value,
    required this.label,
    required this.line,
    required this.abnormal,
    required this.critical,
    required this.textScaler,
  });

  /// How much the user's text size grows the values: 1.0 at 100%. The
  /// layout's geometry is spaced by it so the bigger values keep their room.
  static double factorOf(TextScaler textScaler) => textScaler.scale(14) / 14;

  @override
  void paint(Canvas canvas, Size size) {
    final f = factorOf(textScaler);
    final paint = Paint()
      ..color = line
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    for (final s in layout.segments) {
      canvas.drawLine(Offset(s.x1 * f, s.y1 * f), Offset(s.x2 * f, s.y2 * f), paint);
    }

    for (final slot in layout.slots) {
      _text(canvas, slot.key, label, Offset(slot.x * f, slot.labelY * f));
      final v = fishbone[slot.key];
      final style = switch (v?.flag) {
        null || FishboneFlag.normal => value,
        FishboneFlag.abnormal => value.copyWith(color: abnormal),
        FishboneFlag.critical => value.copyWith(
          color: critical,
          fontWeight: FontWeight.w800,
        ),
      };
      _text(canvas, v?.encoded ?? '-', style, Offset(slot.x * f, slot.y * f));
    }
  }

  /// Paints [text] centred on [at]. Numbers read left to right in either
  /// language, so the direction is fixed.
  void _text(Canvas canvas, String text, TextStyle style, Offset at) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
      textScaler: textScaler,
    )..layout();
    painter.paint(
      canvas,
      Offset(at.dx - painter.width / 2, at.dy - painter.height / 2),
    );
  }

  @override
  bool shouldRepaint(_FishbonePainter old) =>
      old.fishbone != fishbone ||
      old.value != value ||
      old.label != label ||
      old.line != line ||
      old.textScaler != textScaler;
}
