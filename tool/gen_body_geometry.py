"""Generates lib/ui/features/mci/widgets/body_map_geometry.dart from the SVG.

    python3 tool/gen_body_geometry.py \
        tool/assets/human_body_interactive.svg \
        lib/ui/features/mci/widgets/body_map_geometry.dart

Emits, per view, the figure's own box plus the outline and per-region path
data, translated so the box starts at 0,0. Path data stays in SVG's own
syntax and is parsed once at runtime — writing it out as Dart cubicTo calls
would be tens of thousands of lines for no gain.

Region codes here must match lib/data/models/body_region.dart; run
tool/gen_body_regions.py from the same SVG.
"""
import re, sys, pathlib

SVG = pathlib.Path(sys.argv[1])
OUT = pathlib.Path(sys.argv[2])
src = SVG.read_text()

UPPER = {'shoulder', 'arm', 'elbow', 'forearm', 'wrist', 'hand'}
LOWER = {'thigh', 'knee', 'leg', 'ankle', 'foot'}

def zone_of(view, part):
    if part in UPPER: return 'upper_limb'
    if part in LOWER: return 'lower_limb'
    if part in ('head', 'neck'): return 'head_neck'
    if view == 'anterior':
        return {'chest': 'chest', 'abdomen': 'abdomen',
                'pelvis': 'pelvis', 'hip': 'pelvis'}[part]
    return {'upper_back': 'upper_back', 'lower_back': 'lower_back',
            'gluteal': 'gluteal', 'hip': 'gluteal'}[part]

TOKEN = re.compile(r'([MLCZmlczb])|(-?\d+\.?\d*)')
ARITY = {'M': 2, 'L': 2, 'C': 6, 'Z': 0}

def parse(d):
    """[(cmd, [floats])] for absolute M/L/C/Z only."""
    out, cmd, nums = [], None, []
    for m in TOKEN.finditer(d):
        if m.group(1):
            if cmd: out.append((cmd, nums))
            cmd, nums = m.group(1), []
            if cmd not in ARITY:
                raise SystemExit(f'unsupported path command {cmd!r}')
        else:
            nums.append(float(m.group(2)))
    if cmd: out.append((cmd, nums))
    return out

def points(d):
    for cmd, nums in parse(d):
        for i in range(0, len(nums), 2):
            yield nums[i], nums[i + 1]

def fmt(v):
    return f'{v:.2f}'.rstrip('0').rstrip('.') or '0'

def translate(d, ox, oy):
    parts = []
    for cmd, nums in parse(d):
        if cmd == 'Z':
            parts.append('Z')
            continue
        # Every number in M/L/C is a coordinate, alternating x and y.
        moved = [fmt(n - (ox if i % 2 == 0 else oy)) for i, n in enumerate(nums)]
        # Re-emit in fixed-arity chunks so implicit repeats stay unambiguous.
        step = ARITY[cmd]
        for j in range(0, len(moved), step):
            parts.append(f'{cmd if j == 0 else cmd} {" ".join(moved[j:j + step])}')
    return ' '.join(parts)

views = {}
for gid, view in (('outline-front', 'anterior'), ('outline-back', 'posterior')):
    g = re.search(rf'<g id="{gid}"[^>]*>(.*?)</g>', src, re.S)
    ds = re.findall(r'\sd="([^"]+)"', g.group(1))
    assert len(ds) == 1, f'{gid}: expected one outline path, got {len(ds)}'
    views[view] = {'outline': ds[0], 'regions': {}}

for svg_id, view, part, side, d in re.findall(
        r'<path id="([^"]+)" class="hit-region"[^>]*?data-view="([^"]+)" '
        r'data-region="([^"]+)" data-side="([^"]+)"[^>]*?\sd="([^"]+)"', src):
    if side == 'back':
        part, side = f'{part}_back', 'center'
    z = zone_of(view, part)
    zside = side if z in ('upper_limb', 'lower_limb') else 'center'
    views[view]['regions'][f'{view}.{part}.{side}'] = {
        'd': d, 'zone': f'zone.{view}.{z}.{zside}',
    }

blocks = []
for view, data in views.items():
    xs, ys = [], []
    for x, y in points(data['outline']):
        xs.append(x); ys.append(y)
    for r in data['regions'].values():
        for x, y in points(r['d']):
            xs.append(x); ys.append(y)
    ox, oy = min(xs), min(ys)
    w, h = max(xs) - ox, max(ys) - oy

    outline = translate(data['outline'], ox, oy)
    regions = '\n'.join(
        f"    '{code}':\n        '{translate(r['d'], ox, oy)}',"
        for code, r in sorted(data['regions'].items()))
    zones = '\n'.join(
        f"    '{code}': '{r['zone']}',"
        for code, r in sorted(data['regions'].items()))
    blocks.append((view, w, h, outline, regions, zones))

body = ['''// GENERATED FILE — do not edit by hand.
//
// Produced from tool/assets/human_body_interactive.svg by
// tool/gen_body_geometry.py. Region codes match
// lib/data/models/body_region.dart; regenerate both together.

import 'dart:ui';

/// Body-map geometry, in each figure's own coordinate box.
///
/// Coordinates are translated so a figure's box starts at 0,0 and are in the
/// source SVG's units; the widget scales them to fit. A stored mark is
/// normalised against [anteriorSize] / [posteriorSize], so it stays valid as
/// long as the figure keeps its proportions.
class BodyMapGeometry {
  BodyMapGeometry._();
''']

for view, w, h, outline, regions, zones in blocks:
    v = 'anterior' if view == 'anterior' else 'posterior'
    body.append(f'''
  /// The {v} figure's box, in SVG units.
  static const Size {v}Size = Size({fmt(w)}, {fmt(h)});

  /// The drawn body outline.
  static const String {v}Outline =
      '{outline}';

  /// Fine region polygons, keyed by region code.
  static const Map<String, String> {v}Regions = {{
{regions}
  }};
''')

body.append('''
  static Size sizeOf(bool isPosterior) =>
      isPosterior ? posteriorSize : anteriorSize;

  static String outlineOf(bool isPosterior) =>
      isPosterior ? posteriorOutline : anteriorOutline;

  static Map<String, String> regionsOf(bool isPosterior) =>
      isPosterior ? posteriorRegions : anteriorRegions;
}
''')

OUT.write_text(''.join(body))
n = sum(len(v['regions']) for v in views.values())
print(f'wrote {OUT}: {n} region polygons, 2 outlines')
