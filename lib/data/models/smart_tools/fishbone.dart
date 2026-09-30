/// The lab fishbone: what it holds, how it travels in a note, how it is laid out.
///
/// A fishbone is the shorthand clinicians draw for a metabolic panel or a
/// blood count. In a note it is a fenced code block whose info string names
/// the widget:
///
/// ```markdown
/// ```fishbone bmp
/// Na: 138
/// K: 4.1*
/// ```
/// ```
///
/// That keeps the note plain CommonMark. The reader and the PDF recognise the
/// fence and draw the diagram; anything else (the editor, note history, a
/// future reader without the widget) shows the body, which is written to be
/// read as it is. The body is a snapshot: the widget draws what is stored and
/// never asks the laboratory again, because a signed note must not change.
///
/// Both renderers draw from one [FishboneLayout] so screen and paper agree.
library;

import 'package:markdown/markdown.dart' as md;

/// Which panel the diagram is.
enum FishboneKind {
  bmp('bmp', 'BMP'),
  cbc('cbc', 'CBC');

  /// The word after `fishbone` in the fence.
  final String code;
  final String title;

  const FishboneKind(this.code, this.title);

  static FishboneKind? fromCode(String? code) {
    final c = code?.trim().toLowerCase();
    for (final k in values) {
      if (k.code == c) return k;
    }
    return null;
  }

  /// The slots in the order the fence body lists them.
  List<String> get slots => switch (this) {
    bmp => const ['Na', 'K', 'Cl', 'HCO3', 'BUN', 'Cr', 'Glu'],
    cbc => const ['WBC', 'Hb', 'Hct', 'Plt'],
  };

  FishboneLayout get layout => switch (this) {
    bmp => FishboneLayout.bmp,
    cbc => FishboneLayout.cbc,
  };
}

/// How the laboratory flagged a value, as far as the diagram cares.
enum FishboneFlag {
  normal(''),
  abnormal('*'),
  critical('!!');

  /// What follows the value in the fence body.
  final String suffix;

  const FishboneFlag(this.suffix);
}

/// One value on the diagram.
class FishboneValue {
  final String text;
  final FishboneFlag flag;

  const FishboneValue(this.text, [this.flag = FishboneFlag.normal]);

  /// The value as the fence body carries it.
  String get encoded => '$text${flag.suffix}';

  /// Reads `4.1*` back into a value and a flag. A dash means nothing was
  /// reported.
  static FishboneValue? decode(String raw) {
    var text = raw.trim();
    if (text.isEmpty || text == '-') return null;
    var flag = FishboneFlag.normal;
    if (text.endsWith(FishboneFlag.critical.suffix)) {
      flag = FishboneFlag.critical;
      text = text.substring(0, text.length - 2).trimRight();
    } else if (text.endsWith(FishboneFlag.abnormal.suffix)) {
      flag = FishboneFlag.abnormal;
      text = text.substring(0, text.length - 1).trimRight();
    }
    return text.isEmpty ? null : FishboneValue(text, flag);
  }

  @override
  bool operator ==(Object other) =>
      other is FishboneValue && other.text == text && other.flag == flag;

  @override
  int get hashCode => Object.hash(text, flag);

  @override
  String toString() => encoded;
}

/// A fishbone's kind and values, keyed by slot.
class Fishbone {
  /// The first word of a fishbone fence's info string.
  static const String language = 'fishbone';

  static final RegExp _line = RegExp(r'^\s*([A-Za-z0-9]+)\s*:\s*(.*?)\s*$');

  final FishboneKind kind;
  final Map<String, FishboneValue?> values;

  Fishbone(this.kind, Map<String, FishboneValue?> values)
    : values = {for (final s in kind.slots) s: values[s]};

  FishboneValue? operator [](String slot) => values[slot];

  bool get isEmpty => values.values.every((v) => v == null);

  /// The fenced block a note stores.
  String toFence() {
    final buffer = StringBuffer()..writeln('```$language ${kind.code}');
    for (final slot in kind.slots) {
      buffer.writeln('$slot: ${values[slot]?.encoded ?? '-'}');
    }
    buffer.write('```');
    return buffer.toString();
  }

  /// Reads a fence back. Null when this is not a fishbone, or its body
  /// carries no slot this kind knows, so the caller shows the text instead.
  static Fishbone? parse({
    required String? language,
    required String? metadata,
    required String body,
  }) {
    if (language?.trim().toLowerCase() != Fishbone.language) return null;
    final kind = FishboneKind.fromCode(metadata);
    if (kind == null) return null;

    final bySlot = {for (final s in kind.slots) s.toLowerCase(): s};
    final values = <String, FishboneValue?>{};
    var known = 0;
    for (final line in body.split(RegExp(r'\r\n|\r|\n'))) {
      final m = _line.firstMatch(line);
      if (m == null) continue;
      final slot = bySlot[m.group(1)!.toLowerCase()];
      if (slot == null) continue;
      known++;
      values[slot] = FishboneValue.decode(m.group(2)!);
    }
    return known == 0 ? null : Fishbone(kind, values);
  }

  /// Reads a parsed `pre` element, the way both renderers meet it: the
  /// markdown package puts the fence's first word on the code child as a
  /// `language-` class and the rest on the `pre` as metadata.
  static Fishbone? fromCodeBlock(md.Element pre) {
    if (pre.tag != 'pre') return null;
    final children = pre.children;
    if (children == null || children.length != 1) return null;
    final code = children.first;
    if (code is! md.Element || code.tag != 'code') return null;
    final cls = code.attributes['class'];
    if (cls == null || !cls.startsWith('language-')) return null;
    return parse(
      language: cls.substring('language-'.length),
      metadata: pre.attributes['data-metadata'],
      body: code.textContent,
    );
  }

  /// What a screen reader says for the diagram.
  String describe() {
    final parts = <String>[];
    for (final slot in kind.slots) {
      final v = values[slot];
      if (v == null) continue;
      final flag = switch (v.flag) {
        FishboneFlag.normal => '',
        FishboneFlag.abnormal => ' abnormal',
        FishboneFlag.critical => ' critical',
      };
      parts.add('$slot ${v.text}$flag');
    }
    final body = parts.isEmpty ? 'no values' : parts.join(', ');
    return '${kind.title} fishbone: $body';
  }
}

/// A straight line on the diagram, top-left origin.
class FishboneSegment {
  final double x1, y1, x2, y2;

  const FishboneSegment(this.x1, this.y1, this.x2, this.y2);
}

/// Where one slot's value sits, and where its small label goes.
class FishboneSlot {
  final String key;
  final double x;
  final double y;
  final double labelY;

  const FishboneSlot(this.key, this.x, this.y, this.labelY);
}

/// The geometry both renderers draw, in logical units with the origin at the
/// top left. The PDF flips y.
class FishboneLayout {
  final double width;
  final double height;
  final List<FishboneSegment> segments;
  final List<FishboneSlot> slots;

  const FishboneLayout({
    required this.width,
    required this.height,
    required this.segments,
    required this.slots,
  });

  /// The classic grid: sodium, chloride and urea over potassium, bicarbonate
  /// and creatinine, with glucose off the right in a chevron.
  static const FishboneLayout bmp = FishboneLayout(
    width: 320,
    height: 84,
    segments: [
      FishboneSegment(8, 42, 224, 42),
      FishboneSegment(80, 8, 80, 76),
      FishboneSegment(152, 8, 152, 76),
      FishboneSegment(224, 42, 252, 12),
      FishboneSegment(224, 42, 252, 72),
    ],
    slots: [
      FishboneSlot('Na', 44, 30, 16),
      FishboneSlot('Cl', 116, 30, 16),
      FishboneSlot('BUN', 188, 30, 16),
      FishboneSlot('K', 44, 64, 50),
      FishboneSlot('HCO3', 116, 64, 50),
      FishboneSlot('Cr', 188, 64, 50),
      FishboneSlot('Glu', 286, 46, 32),
    ],
  );

  /// The cross: white cells to the left, platelets to the right,
  /// haemoglobin above the crossing and haematocrit below it.
  static const FishboneLayout cbc = FishboneLayout(
    width: 240,
    height: 84,
    segments: [
      FishboneSegment(72, 14, 168, 70),
      FishboneSegment(72, 70, 168, 14),
    ],
    slots: [
      FishboneSlot('WBC', 36, 46, 32),
      FishboneSlot('Hb', 120, 24, 10),
      FishboneSlot('Hct', 120, 68, 54),
      FishboneSlot('Plt', 204, 46, 32),
    ],
  );
}
