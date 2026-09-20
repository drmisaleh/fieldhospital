"""Generates lib/data/models/body_region.dart from the body-map SVG.

    python3 tool/gen_body_regions.py \
        tool/assets/human_body_interactive.svg \
        lib/data/models/body_region.dart

Kept out of the build: the catalogue is a stable, persisted vocabulary, so it
is generated once and committed, not regenerated at build time. Re-run only
when the SVG's hit regions change, and review the diff — every code in here
may already be stored in a patient record.

Changing an existing code is a data migration, not an edit.
"""
import re, pathlib, sys

SVG = pathlib.Path(sys.argv[1])
OUT = pathlib.Path(sys.argv[2])

UPPER_LIMB = {'shoulder', 'arm', 'elbow', 'forearm', 'wrist', 'hand'}
LOWER_LIMB = {'thigh', 'knee', 'leg', 'ankle', 'foot'}

PART_NAMES = {
    'head': 'Head', 'neck': 'Neck', 'chest': 'Chest', 'abdomen': 'Abdomen',
    'pelvis': 'Pelvis', 'hip': 'Hip', 'shoulder': 'Shoulder',
    'arm': 'Upper Arm', 'elbow': 'Elbow', 'forearm': 'Forearm',
    'wrist': 'Wrist', 'hand': 'Hand', 'thigh': 'Thigh', 'knee': 'Knee',
    'leg': 'Lower Leg', 'ankle': 'Ankle', 'foot': 'Foot',
    'upper_back': 'Upper Back', 'lower_back': 'Lower Back',
    'gluteal': 'Buttock',
}
ZONE_NAMES = {
    'head_neck': 'Head & Neck', 'chest': 'Chest', 'abdomen': 'Abdomen',
    'pelvis': 'Pelvis', 'upper_limb': 'Arm', 'lower_limb': 'Leg',
    'upper_back': 'Upper Back', 'lower_back': 'Lower Back',
    'gluteal': 'Buttocks',
}

def zone_for(view, part):
    if part in UPPER_LIMB: return 'upper_limb'
    if part in LOWER_LIMB: return 'lower_limb'
    if part in ('head', 'neck'): return 'head_neck'
    if view == 'anterior':
        return {'chest': 'chest', 'abdomen': 'abdomen',
                'pelvis': 'pelvis', 'hip': 'pelvis'}[part]
    return {'upper_back': 'upper_back', 'lower_back': 'lower_back',
            'gluteal': 'gluteal', 'hip': 'gluteal'}[part]

def display(base, side):
    return f'{side.capitalize()} {base}' if side in ('left', 'right') else base

src = SVG.read_text()
rows = re.findall(
    r'<path id="([^"]+)" class="hit-region"[^>]*?data-view="([^"]+)" '
    r'data-region="([^"]+)" data-side="([^"]+)"[^>]*?\sd="([^"]+)"', src)
assert rows, 'no hit regions found'

def polygon_area(d):
    """Shoelace area of an M/L/Z polygon."""
    n = [float(x) for x in re.findall(r'-?\d+\.?\d*', d)]
    pts = list(zip(n[0::2], n[1::2]))
    total = 0.0
    for i in range(len(pts)):
        x1, y1 = pts[i]
        x2, y2 = pts[(i + 1) % len(pts)]
        total += x1 * y2 - x2 * y1
    return abs(total) / 2

fine, zones = [], {}
for svg_id, view, part, side, d in rows:
    if side == 'back':                      # data-region="upper"/"lower"
        part, side = f'{part}_back', 'center'
    zone = zone_for(view, part)
    zone_side = side if zone in ('upper_limb', 'lower_limb') else 'center'
    zone_code = f'zone.{view}.{zone}.{zone_side}'
    zones[zone_code] = (view, zone, zone_side)
    fine.append({
        'code': f'{view}.{part}.{side}',
        'name': display(PART_NAMES[part], side),
        'view': view, 'side': side,
        'parent': zone_code, 'svgId': svg_id,
        'area': polygon_area(d),
    })

# Each region's share of its zone, by drawn area. A zone carries a clinical
# Rule of Nines weight; how that weight divides between the regions inside it
# is geometry, so it is measured here rather than invented.
zone_area = {}
for r in fine:
    zone_area[r['parent']] = zone_area.get(r['parent'], 0.0) + r['area']
for r in fine:
    r['share'] = r['area'] / zone_area[r['parent']]

coarse = [{
    'code': code, 'name': display(ZONE_NAMES[zone], side),
    'view': view, 'side': side, 'parent': None, 'svgId': None,
} for code, (view, zone, side) in sorted(zones.items())]

# Region names written by the pre-SVG body map. Coarse targets where the old
# region genuinely spanned several of the new ones; nothing is invented.
LEGACY = {
    'Head': 'anterior.head.center',
    'Face / Neck': 'anterior.neck.center',
    'Chest': 'anterior.chest.center',
    'Abdomen': 'anterior.abdomen.center',
    'Pelvis': 'anterior.pelvis.center',
    'Right Arm': 'zone.anterior.upper_limb.right',
    'Left Arm': 'zone.anterior.upper_limb.left',
    'Right Leg': 'zone.anterior.lower_limb.right',
    'Left Leg': 'zone.anterior.lower_limb.left',
    'Occiput / Neck': 'zone.posterior.head_neck.center',
    'Upper Back': 'posterior.upper_back.center',
    'Lower Back': 'posterior.lower_back.center',
    'Buttocks': 'posterior.gluteal.center',
    'Right Post. Arm': 'zone.posterior.upper_limb.right',
    'Left Post. Arm': 'zone.posterior.upper_limb.left',
    'Right Post. Leg': 'zone.posterior.lower_limb.right',
    'Left Post. Leg': 'zone.posterior.lower_limb.left',
}

def dart_entry(r):
    parent = f"'{r['parent']}'" if r['parent'] else 'null'
    svg = f"'{r['svgId']}'" if r['svgId'] else 'null'
    share = f"{r['share']:.5f}" if r.get('share') is not None else '1'
    return (f"    BodyRegion(\n"
            f"      code: '{r['code']}',\n"
            f"      displayName: '{r['name']}',\n"
            f"      view: BodyView.{r['view']},\n"
            f"      side: BodySide.{r['side']},\n"
            f"      parentCode: {parent},\n"
            f"      svgId: {svg},\n"
            f"      areaShare: {share},\n"
            f"    ),")

all_codes = {r['code'] for r in fine} | {r['code'] for r in coarse}
assert len(all_codes) == len(fine) + len(coarse), 'duplicate region codes'
for name, code in LEGACY.items():
    assert code in all_codes, f'legacy {name!r} -> unknown code {code}'

body = f'''// GENERATED FILE — do not edit by hand.
//
// Produced from human_body_interactive.svg by
// scratchpad/gen_body_regions.py. Re-run only when that SVG's hit regions
// change, and review the diff carefully: every code below is a persisted
// value that may already appear in a patient's record.

/// Which figure a region belongs to.
///
/// Codes read `<view>.<part>.<side>` for a fine region and
/// `zone.<view>.<zone>.<side>` for a coarse one — a zone needs its own
/// namespace because several contain exactly one region of the same name.
enum BodyView {{ anterior, posterior }}

/// Which side of the patient — not of the viewer.
enum BodySide {{ left, right, center }}

/// One region of the body map.
///
/// [code] is the stable identifier that gets persisted. [displayName] is for
/// humans and may be reworded freely; the code may not.
class BodyRegion {{
  final String code;
  final String displayName;
  final BodyView view;
  final BodySide side;

  /// The coarse zone this belongs to, or null if this *is* a coarse zone.
  ///
  /// Rapid intake records the zone; detailed documentation records the fine
  /// region. Both are valid stored values.
  final String? parentCode;

  /// Matching hit-region id in the source SVG, for the geometry that gets
  /// generated alongside. Null for coarse zones, which have no single path.
  final String? svgId;

  /// This region's share of its zone's drawn area, 0..1; 1 for a zone.
  ///
  /// A zone carries a clinical Rule of Nines weight. How that weight divides
  /// between the regions inside it is geometry, not a clinical figure, so it
  /// is measured off the figure rather than invented. See BurnTbsa.
  final double areaShare;

  const BodyRegion({{
    required this.code,
    required this.displayName,
    required this.view,
    required this.side,
    this.parentCode,
    this.svgId,
    this.areaShare = 1,
  }});

  bool get isPosterior => view == BodyView.posterior;

  /// A coarse zone, as recorded by rapid intake.
  bool get isCoarse => parentCode == null;

  /// How this reads with its view spelled out, e.g. 'Left Shoulder (Back)'.
  String get qualifiedName =>
      isPosterior ? '$displayName (Back)' : displayName;

  @override
  String toString() => code;
}}

/// The body-map vocabulary: {len(coarse)} coarse zones and {len(fine)} fine regions.
class BodyRegions {{
  BodyRegions._();

  /// Coarse zones, recorded by rapid intake.
  static const List<BodyRegion> coarse = [
{chr(10).join(dart_entry(r) for r in coarse)}
  ];

  /// Fine regions, recorded when there is time to be precise.
  static const List<BodyRegion> fine = [
{chr(10).join(dart_entry(r) for r in fine)}
  ];

  static const List<BodyRegion> all = [...coarse, ...fine];

  static final Map<String, BodyRegion> _byCode = {{
    for (final r in all) r.code: r,
  }};

  static final Map<String, BodyRegion> _bySvgId = {{
    for (final r in all)
      if (r.svgId != null) r.svgId!: r,
  }};

  /// Region names written by the body map that preceded the SVG vocabulary.
  ///
  /// Old regions that genuinely spanned several new ones map to the coarse
  /// zone rather than guessing a fine region.
  static const Map<String, String> legacyNames = {{
{chr(10).join(f"    '{k}': '{v}'," for k, v in LEGACY.items())}
  }};

  static BodyRegion? byCode(String? code) =>
      code == null ? null : _byCode[code];

  static BodyRegion? bySvgId(String svgId) => _bySvgId[svgId];

  /// Resolves a region name written by the old body map. Returns null for
  /// anything unrecognised — including 'General', which never named a region.
  static BodyRegion? fromLegacyName(String? name) =>
      name == null ? null : _byCode[legacyNames[name]];

  static List<BodyRegion> forView(BodyView view, {{bool coarseOnly = false}}) =>
      (coarseOnly ? coarse : all).where((r) => r.view == view).toList();

  /// The fine regions belonging to a coarse zone.
  static List<BodyRegion> childrenOf(String coarseCode) =>
      fine.where((r) => r.parentCode == coarseCode).toList();

  /// The coarse zone a region rolls up to — itself, if it is already one.
  static BodyRegion? zoneOf(String code) {{
    final region = _byCode[code];
    if (region == null) return null;
    return region.isCoarse ? region : _byCode[region.parentCode!];
  }}
}}
'''
OUT.write_text(body)
print(f'wrote {OUT}: {len(coarse)} coarse + {len(fine)} fine regions')
