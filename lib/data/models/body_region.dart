// GENERATED FILE — do not edit by hand.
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
enum BodyView { anterior, posterior }

/// Which side of the patient — not of the viewer.
enum BodySide { left, right, center }

/// One region of the body map.
///
/// [code] is the stable identifier that gets persisted. [displayName] is for
/// humans and may be reworded freely; the code may not.
class BodyRegion {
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

  const BodyRegion({
    required this.code,
    required this.displayName,
    required this.view,
    required this.side,
    this.parentCode,
    this.svgId,
    this.areaShare = 1,
  });

  bool get isPosterior => view == BodyView.posterior;

  /// A coarse zone, as recorded by rapid intake.
  bool get isCoarse => parentCode == null;

  /// How this reads with its view spelled out, e.g. 'Left Shoulder (Back)'.
  String get qualifiedName =>
      isPosterior ? '$displayName (Back)' : displayName;

  @override
  String toString() => code;
}

/// The body-map vocabulary: 16 coarse zones and 58 fine regions.
class BodyRegions {
  BodyRegions._();

  /// Coarse zones, recorded by rapid intake.
  static const List<BodyRegion> coarse = [
    BodyRegion(
      code: 'zone.anterior.abdomen.center',
      displayName: 'Abdomen',
      view: BodyView.anterior,
      side: BodySide.center,
      parentCode: null,
      svgId: null,
      areaShare: 1,
    ),
    BodyRegion(
      code: 'zone.anterior.chest.center',
      displayName: 'Chest',
      view: BodyView.anterior,
      side: BodySide.center,
      parentCode: null,
      svgId: null,
      areaShare: 1,
    ),
    BodyRegion(
      code: 'zone.anterior.head_neck.center',
      displayName: 'Head & Neck',
      view: BodyView.anterior,
      side: BodySide.center,
      parentCode: null,
      svgId: null,
      areaShare: 1,
    ),
    BodyRegion(
      code: 'zone.anterior.lower_limb.left',
      displayName: 'Left Leg',
      view: BodyView.anterior,
      side: BodySide.left,
      parentCode: null,
      svgId: null,
      areaShare: 1,
    ),
    BodyRegion(
      code: 'zone.anterior.lower_limb.right',
      displayName: 'Right Leg',
      view: BodyView.anterior,
      side: BodySide.right,
      parentCode: null,
      svgId: null,
      areaShare: 1,
    ),
    BodyRegion(
      code: 'zone.anterior.pelvis.center',
      displayName: 'Pelvis',
      view: BodyView.anterior,
      side: BodySide.center,
      parentCode: null,
      svgId: null,
      areaShare: 1,
    ),
    BodyRegion(
      code: 'zone.anterior.upper_limb.left',
      displayName: 'Left Arm',
      view: BodyView.anterior,
      side: BodySide.left,
      parentCode: null,
      svgId: null,
      areaShare: 1,
    ),
    BodyRegion(
      code: 'zone.anterior.upper_limb.right',
      displayName: 'Right Arm',
      view: BodyView.anterior,
      side: BodySide.right,
      parentCode: null,
      svgId: null,
      areaShare: 1,
    ),
    BodyRegion(
      code: 'zone.posterior.gluteal.center',
      displayName: 'Buttocks',
      view: BodyView.posterior,
      side: BodySide.center,
      parentCode: null,
      svgId: null,
      areaShare: 1,
    ),
    BodyRegion(
      code: 'zone.posterior.head_neck.center',
      displayName: 'Head & Neck',
      view: BodyView.posterior,
      side: BodySide.center,
      parentCode: null,
      svgId: null,
      areaShare: 1,
    ),
    BodyRegion(
      code: 'zone.posterior.lower_back.center',
      displayName: 'Lower Back',
      view: BodyView.posterior,
      side: BodySide.center,
      parentCode: null,
      svgId: null,
      areaShare: 1,
    ),
    BodyRegion(
      code: 'zone.posterior.lower_limb.left',
      displayName: 'Left Leg',
      view: BodyView.posterior,
      side: BodySide.left,
      parentCode: null,
      svgId: null,
      areaShare: 1,
    ),
    BodyRegion(
      code: 'zone.posterior.lower_limb.right',
      displayName: 'Right Leg',
      view: BodyView.posterior,
      side: BodySide.right,
      parentCode: null,
      svgId: null,
      areaShare: 1,
    ),
    BodyRegion(
      code: 'zone.posterior.upper_back.center',
      displayName: 'Upper Back',
      view: BodyView.posterior,
      side: BodySide.center,
      parentCode: null,
      svgId: null,
      areaShare: 1,
    ),
    BodyRegion(
      code: 'zone.posterior.upper_limb.left',
      displayName: 'Left Arm',
      view: BodyView.posterior,
      side: BodySide.left,
      parentCode: null,
      svgId: null,
      areaShare: 1,
    ),
    BodyRegion(
      code: 'zone.posterior.upper_limb.right',
      displayName: 'Right Arm',
      view: BodyView.posterior,
      side: BodySide.right,
      parentCode: null,
      svgId: null,
      areaShare: 1,
    ),
  ];

  /// Fine regions, recorded when there is time to be precise.
  static const List<BodyRegion> fine = [
    BodyRegion(
      code: 'anterior.abdomen.center',
      displayName: 'Abdomen',
      view: BodyView.anterior,
      side: BodySide.center,
      parentCode: 'zone.anterior.abdomen.center',
      svgId: 'front-abdomen',
      areaShare: 1.00000,
    ),
    BodyRegion(
      code: 'anterior.ankle.left',
      displayName: 'Left Ankle',
      view: BodyView.anterior,
      side: BodySide.left,
      parentCode: 'zone.anterior.lower_limb.left',
      svgId: 'front-ankle-left',
      areaShare: 0.04743,
    ),
    BodyRegion(
      code: 'anterior.ankle.right',
      displayName: 'Right Ankle',
      view: BodyView.anterior,
      side: BodySide.right,
      parentCode: 'zone.anterior.lower_limb.right',
      svgId: 'front-ankle-right',
      areaShare: 0.04756,
    ),
    BodyRegion(
      code: 'anterior.arm.left',
      displayName: 'Left Upper Arm',
      view: BodyView.anterior,
      side: BodySide.left,
      parentCode: 'zone.anterior.upper_limb.left',
      svgId: 'front-arm-left',
      areaShare: 0.19098,
    ),
    BodyRegion(
      code: 'anterior.arm.right',
      displayName: 'Right Upper Arm',
      view: BodyView.anterior,
      side: BodySide.right,
      parentCode: 'zone.anterior.upper_limb.right',
      svgId: 'front-arm-right',
      areaShare: 0.18462,
    ),
    BodyRegion(
      code: 'anterior.chest.center',
      displayName: 'Chest',
      view: BodyView.anterior,
      side: BodySide.center,
      parentCode: 'zone.anterior.chest.center',
      svgId: 'front-chest',
      areaShare: 1.00000,
    ),
    BodyRegion(
      code: 'anterior.elbow.left',
      displayName: 'Left Elbow',
      view: BodyView.anterior,
      side: BodySide.left,
      parentCode: 'zone.anterior.upper_limb.left',
      svgId: 'front-elbow-left',
      areaShare: 0.07457,
    ),
    BodyRegion(
      code: 'anterior.elbow.right',
      displayName: 'Right Elbow',
      view: BodyView.anterior,
      side: BodySide.right,
      parentCode: 'zone.anterior.upper_limb.right',
      svgId: 'front-elbow-right',
      areaShare: 0.07217,
    ),
    BodyRegion(
      code: 'anterior.foot.left',
      displayName: 'Left Foot',
      view: BodyView.anterior,
      side: BodySide.left,
      parentCode: 'zone.anterior.lower_limb.left',
      svgId: 'front-foot-left',
      areaShare: 0.06722,
    ),
    BodyRegion(
      code: 'anterior.foot.right',
      displayName: 'Right Foot',
      view: BodyView.anterior,
      side: BodySide.right,
      parentCode: 'zone.anterior.lower_limb.right',
      svgId: 'front-foot-right',
      areaShare: 0.06616,
    ),
    BodyRegion(
      code: 'anterior.forearm.left',
      displayName: 'Left Forearm',
      view: BodyView.anterior,
      side: BodySide.left,
      parentCode: 'zone.anterior.upper_limb.left',
      svgId: 'front-forearm-left',
      areaShare: 0.30817,
    ),
    BodyRegion(
      code: 'anterior.forearm.right',
      displayName: 'Right Forearm',
      view: BodyView.anterior,
      side: BodySide.right,
      parentCode: 'zone.anterior.upper_limb.right',
      svgId: 'front-forearm-right',
      areaShare: 0.29494,
    ),
    BodyRegion(
      code: 'anterior.hand.left',
      displayName: 'Left Hand',
      view: BodyView.anterior,
      side: BodySide.left,
      parentCode: 'zone.anterior.upper_limb.left',
      svgId: 'front-hand-left',
      areaShare: 0.26222,
    ),
    BodyRegion(
      code: 'anterior.hand.right',
      displayName: 'Right Hand',
      view: BodyView.anterior,
      side: BodySide.right,
      parentCode: 'zone.anterior.upper_limb.right',
      svgId: 'front-hand-right',
      areaShare: 0.28273,
    ),
    BodyRegion(
      code: 'anterior.head.center',
      displayName: 'Head',
      view: BodyView.anterior,
      side: BodySide.center,
      parentCode: 'zone.anterior.head_neck.center',
      svgId: 'front-head',
      areaShare: 0.74581,
    ),
    BodyRegion(
      code: 'anterior.hip.left',
      displayName: 'Left Hip',
      view: BodyView.anterior,
      side: BodySide.left,
      parentCode: 'zone.anterior.pelvis.center',
      svgId: 'front-hip-left',
      areaShare: 0.19344,
    ),
    BodyRegion(
      code: 'anterior.hip.right',
      displayName: 'Right Hip',
      view: BodyView.anterior,
      side: BodySide.right,
      parentCode: 'zone.anterior.pelvis.center',
      svgId: 'front-hip-right',
      areaShare: 0.25380,
    ),
    BodyRegion(
      code: 'anterior.knee.left',
      displayName: 'Left Knee',
      view: BodyView.anterior,
      side: BodySide.left,
      parentCode: 'zone.anterior.lower_limb.left',
      svgId: 'front-knee-left',
      areaShare: 0.13344,
    ),
    BodyRegion(
      code: 'anterior.knee.right',
      displayName: 'Right Knee',
      view: BodyView.anterior,
      side: BodySide.right,
      parentCode: 'zone.anterior.lower_limb.right',
      svgId: 'front-knee-right',
      areaShare: 0.12709,
    ),
    BodyRegion(
      code: 'anterior.leg.left',
      displayName: 'Left Lower Leg',
      view: BodyView.anterior,
      side: BodySide.left,
      parentCode: 'zone.anterior.lower_limb.left',
      svgId: 'front-leg-left',
      areaShare: 0.26334,
    ),
    BodyRegion(
      code: 'anterior.leg.right',
      displayName: 'Right Lower Leg',
      view: BodyView.anterior,
      side: BodySide.right,
      parentCode: 'zone.anterior.lower_limb.right',
      svgId: 'front-leg-right',
      areaShare: 0.26417,
    ),
    BodyRegion(
      code: 'anterior.neck.center',
      displayName: 'Neck',
      view: BodyView.anterior,
      side: BodySide.center,
      parentCode: 'zone.anterior.head_neck.center',
      svgId: 'front-neck',
      areaShare: 0.25419,
    ),
    BodyRegion(
      code: 'anterior.pelvis.center',
      displayName: 'Pelvis',
      view: BodyView.anterior,
      side: BodySide.center,
      parentCode: 'zone.anterior.pelvis.center',
      svgId: 'front-pelvis',
      areaShare: 0.55276,
    ),
    BodyRegion(
      code: 'anterior.shoulder.left',
      displayName: 'Left Shoulder',
      view: BodyView.anterior,
      side: BodySide.left,
      parentCode: 'zone.anterior.upper_limb.left',
      svgId: 'front-shoulder-left',
      areaShare: 0.08168,
    ),
    BodyRegion(
      code: 'anterior.shoulder.right',
      displayName: 'Right Shoulder',
      view: BodyView.anterior,
      side: BodySide.right,
      parentCode: 'zone.anterior.upper_limb.right',
      svgId: 'front-shoulder-right',
      areaShare: 0.08509,
    ),
    BodyRegion(
      code: 'anterior.thigh.left',
      displayName: 'Left Thigh',
      view: BodyView.anterior,
      side: BodySide.left,
      parentCode: 'zone.anterior.lower_limb.left',
      svgId: 'front-thigh-left',
      areaShare: 0.48857,
    ),
    BodyRegion(
      code: 'anterior.thigh.right',
      displayName: 'Right Thigh',
      view: BodyView.anterior,
      side: BodySide.right,
      parentCode: 'zone.anterior.lower_limb.right',
      svgId: 'front-thigh-right',
      areaShare: 0.49502,
    ),
    BodyRegion(
      code: 'anterior.wrist.left',
      displayName: 'Left Wrist',
      view: BodyView.anterior,
      side: BodySide.left,
      parentCode: 'zone.anterior.upper_limb.left',
      svgId: 'front-wrist-left',
      areaShare: 0.08239,
    ),
    BodyRegion(
      code: 'anterior.wrist.right',
      displayName: 'Right Wrist',
      view: BodyView.anterior,
      side: BodySide.right,
      parentCode: 'zone.anterior.upper_limb.right',
      svgId: 'front-wrist-right',
      areaShare: 0.08044,
    ),
    BodyRegion(
      code: 'posterior.ankle.left',
      displayName: 'Left Ankle',
      view: BodyView.posterior,
      side: BodySide.left,
      parentCode: 'zone.posterior.lower_limb.left',
      svgId: 'back-ankle-left',
      areaShare: 0.05813,
    ),
    BodyRegion(
      code: 'posterior.ankle.right',
      displayName: 'Right Ankle',
      view: BodyView.posterior,
      side: BodySide.right,
      parentCode: 'zone.posterior.lower_limb.right',
      svgId: 'back-ankle-right',
      areaShare: 0.05195,
    ),
    BodyRegion(
      code: 'posterior.arm.left',
      displayName: 'Left Upper Arm',
      view: BodyView.posterior,
      side: BodySide.left,
      parentCode: 'zone.posterior.upper_limb.left',
      svgId: 'back-arm-left',
      areaShare: 0.16440,
    ),
    BodyRegion(
      code: 'posterior.arm.right',
      displayName: 'Right Upper Arm',
      view: BodyView.posterior,
      side: BodySide.right,
      parentCode: 'zone.posterior.upper_limb.right',
      svgId: 'back-arm-right',
      areaShare: 0.16997,
    ),
    BodyRegion(
      code: 'posterior.elbow.left',
      displayName: 'Left Elbow',
      view: BodyView.posterior,
      side: BodySide.left,
      parentCode: 'zone.posterior.upper_limb.left',
      svgId: 'back-elbow-left',
      areaShare: 0.06928,
    ),
    BodyRegion(
      code: 'posterior.elbow.right',
      displayName: 'Right Elbow',
      view: BodyView.posterior,
      side: BodySide.right,
      parentCode: 'zone.posterior.upper_limb.right',
      svgId: 'back-elbow-right',
      areaShare: 0.07133,
    ),
    BodyRegion(
      code: 'posterior.foot.left',
      displayName: 'Left Foot',
      view: BodyView.posterior,
      side: BodySide.left,
      parentCode: 'zone.posterior.lower_limb.left',
      svgId: 'back-foot-left',
      areaShare: 0.04612,
    ),
    BodyRegion(
      code: 'posterior.foot.right',
      displayName: 'Right Foot',
      view: BodyView.posterior,
      side: BodySide.right,
      parentCode: 'zone.posterior.lower_limb.right',
      svgId: 'back-foot-right',
      areaShare: 0.04510,
    ),
    BodyRegion(
      code: 'posterior.forearm.left',
      displayName: 'Left Forearm',
      view: BodyView.posterior,
      side: BodySide.left,
      parentCode: 'zone.posterior.upper_limb.left',
      svgId: 'back-forearm-left',
      areaShare: 0.28671,
    ),
    BodyRegion(
      code: 'posterior.forearm.right',
      displayName: 'Right Forearm',
      view: BodyView.posterior,
      side: BodySide.right,
      parentCode: 'zone.posterior.upper_limb.right',
      svgId: 'back-forearm-right',
      areaShare: 0.29198,
    ),
    BodyRegion(
      code: 'posterior.gluteal.center',
      displayName: 'Buttock',
      view: BodyView.posterior,
      side: BodySide.center,
      parentCode: 'zone.posterior.gluteal.center',
      svgId: 'back-gluteal',
      areaShare: 0.62993,
    ),
    BodyRegion(
      code: 'posterior.hand.left',
      displayName: 'Left Hand',
      view: BodyView.posterior,
      side: BodySide.left,
      parentCode: 'zone.posterior.upper_limb.left',
      svgId: 'back-hand-left',
      areaShare: 0.28389,
    ),
    BodyRegion(
      code: 'posterior.hand.right',
      displayName: 'Right Hand',
      view: BodyView.posterior,
      side: BodySide.right,
      parentCode: 'zone.posterior.upper_limb.right',
      svgId: 'back-hand-right',
      areaShare: 0.28221,
    ),
    BodyRegion(
      code: 'posterior.head.center',
      displayName: 'Head',
      view: BodyView.posterior,
      side: BodySide.center,
      parentCode: 'zone.posterior.head_neck.center',
      svgId: 'back-head',
      areaShare: 0.76731,
    ),
    BodyRegion(
      code: 'posterior.hip.left',
      displayName: 'Left Hip',
      view: BodyView.posterior,
      side: BodySide.left,
      parentCode: 'zone.posterior.gluteal.center',
      svgId: 'back-hip-left',
      areaShare: 0.21245,
    ),
    BodyRegion(
      code: 'posterior.hip.right',
      displayName: 'Right Hip',
      view: BodyView.posterior,
      side: BodySide.right,
      parentCode: 'zone.posterior.gluteal.center',
      svgId: 'back-hip-right',
      areaShare: 0.15762,
    ),
    BodyRegion(
      code: 'posterior.knee.left',
      displayName: 'Left Knee',
      view: BodyView.posterior,
      side: BodySide.left,
      parentCode: 'zone.posterior.lower_limb.left',
      svgId: 'back-knee-left',
      areaShare: 0.13699,
    ),
    BodyRegion(
      code: 'posterior.knee.right',
      displayName: 'Right Knee',
      view: BodyView.posterior,
      side: BodySide.right,
      parentCode: 'zone.posterior.lower_limb.right',
      svgId: 'back-knee-right',
      areaShare: 0.14191,
    ),
    BodyRegion(
      code: 'posterior.leg.left',
      displayName: 'Left Lower Leg',
      view: BodyView.posterior,
      side: BodySide.left,
      parentCode: 'zone.posterior.lower_limb.left',
      svgId: 'back-leg-left',
      areaShare: 0.27097,
    ),
    BodyRegion(
      code: 'posterior.leg.right',
      displayName: 'Right Lower Leg',
      view: BodyView.posterior,
      side: BodySide.right,
      parentCode: 'zone.posterior.lower_limb.right',
      svgId: 'back-leg-right',
      areaShare: 0.26620,
    ),
    BodyRegion(
      code: 'posterior.lower_back.center',
      displayName: 'Lower Back',
      view: BodyView.posterior,
      side: BodySide.center,
      parentCode: 'zone.posterior.lower_back.center',
      svgId: 'back-lower-back',
      areaShare: 1.00000,
    ),
    BodyRegion(
      code: 'posterior.neck.center',
      displayName: 'Neck',
      view: BodyView.posterior,
      side: BodySide.center,
      parentCode: 'zone.posterior.head_neck.center',
      svgId: 'back-neck',
      areaShare: 0.23269,
    ),
    BodyRegion(
      code: 'posterior.shoulder.left',
      displayName: 'Left Shoulder',
      view: BodyView.posterior,
      side: BodySide.left,
      parentCode: 'zone.posterior.upper_limb.left',
      svgId: 'back-shoulder-left',
      areaShare: 0.11446,
    ),
    BodyRegion(
      code: 'posterior.shoulder.right',
      displayName: 'Right Shoulder',
      view: BodyView.posterior,
      side: BodySide.right,
      parentCode: 'zone.posterior.upper_limb.right',
      svgId: 'back-shoulder-right',
      areaShare: 0.10247,
    ),
    BodyRegion(
      code: 'posterior.thigh.left',
      displayName: 'Left Thigh',
      view: BodyView.posterior,
      side: BodySide.left,
      parentCode: 'zone.posterior.lower_limb.left',
      svgId: 'back-thigh-left',
      areaShare: 0.48779,
    ),
    BodyRegion(
      code: 'posterior.thigh.right',
      displayName: 'Right Thigh',
      view: BodyView.posterior,
      side: BodySide.right,
      parentCode: 'zone.posterior.lower_limb.right',
      svgId: 'back-thigh-right',
      areaShare: 0.49485,
    ),
    BodyRegion(
      code: 'posterior.upper_back.center',
      displayName: 'Upper Back',
      view: BodyView.posterior,
      side: BodySide.center,
      parentCode: 'zone.posterior.upper_back.center',
      svgId: 'back-upper-back',
      areaShare: 1.00000,
    ),
    BodyRegion(
      code: 'posterior.wrist.left',
      displayName: 'Left Wrist',
      view: BodyView.posterior,
      side: BodySide.left,
      parentCode: 'zone.posterior.upper_limb.left',
      svgId: 'back-wrist-left',
      areaShare: 0.08127,
    ),
    BodyRegion(
      code: 'posterior.wrist.right',
      displayName: 'Right Wrist',
      view: BodyView.posterior,
      side: BodySide.right,
      parentCode: 'zone.posterior.upper_limb.right',
      svgId: 'back-wrist-right',
      areaShare: 0.08204,
    ),
  ];

  static const List<BodyRegion> all = [...coarse, ...fine];

  static final Map<String, BodyRegion> _byCode = {
    for (final r in all) r.code: r,
  };

  static final Map<String, BodyRegion> _bySvgId = {
    for (final r in all)
      if (r.svgId != null) r.svgId!: r,
  };

  /// Region names written by the body map that preceded the SVG vocabulary.
  ///
  /// Old regions that genuinely spanned several new ones map to the coarse
  /// zone rather than guessing a fine region.
  static const Map<String, String> legacyNames = {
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
  };

  static BodyRegion? byCode(String? code) =>
      code == null ? null : _byCode[code];

  static BodyRegion? bySvgId(String svgId) => _bySvgId[svgId];

  /// Resolves a region name written by the old body map. Returns null for
  /// anything unrecognised — including 'General', which never named a region.
  static BodyRegion? fromLegacyName(String? name) =>
      name == null ? null : _byCode[legacyNames[name]];

  static List<BodyRegion> forView(BodyView view, {bool coarseOnly = false}) =>
      (coarseOnly ? coarse : all).where((r) => r.view == view).toList();

  /// The fine regions belonging to a coarse zone.
  static List<BodyRegion> childrenOf(String coarseCode) =>
      fine.where((r) => r.parentCode == coarseCode).toList();

  /// The coarse zone a region rolls up to — itself, if it is already one.
  static BodyRegion? zoneOf(String code) {
    final region = _byCode[code];
    if (region == null) return null;
    return region.isCoarse ? region : _byCode[region.parentCode!];
  }
}
