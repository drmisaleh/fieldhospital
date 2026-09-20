import 'body_region.dart';
import 'mci_intake.dart';

/// Total Body Surface Area burned, by the Rule of Nines.
///
/// **Adult proportions only.** A child's head is a far larger share of body
/// surface and the legs a far smaller one, so applying these weights to a
/// child overestimates limb burns and underestimates head burns — in a
/// direction that under-resuscitates. [appliesTo] gates this; paediatric
/// estimation needs a Lund–Browder chart, which this does not implement.
///
/// Hand-authored on purpose, and kept out of body_region.dart, which is
/// generated: these are clinical figures and must not be silently rewritten
/// by re-running a script.
class BurnTbsa {
  BurnTbsa._();

  /// Percent of total body surface for each coarse zone. Sums to 100.
  ///
  /// Standard Rule of Nines: head and neck 9, each arm 9, each leg 18,
  /// anterior trunk 18, posterior trunk 18, perineum 1 — each split front
  /// and back where the zones split.
  ///
  /// Two places where the zones are finer than the rule, and how they were
  /// resolved:
  ///  * The posterior trunk's 18 covers the buttocks. This splits it as
  ///    upper back 6.5, lower back 6.5, buttocks 5 — the 5 being the usual
  ///    2.5 per buttock.
  ///  * The anterior pelvis zone carries the perineum's 1, the rest of the
  ///    anterior trunk being accounted for by chest and abdomen.
  static const Map<String, double> zoneWeights = {
    // Anterior — 50.5
    'zone.anterior.head_neck.center': 4.5,
    'zone.anterior.chest.center': 9.0,
    'zone.anterior.abdomen.center': 9.0,
    'zone.anterior.pelvis.center': 1.0,
    'zone.anterior.upper_limb.left': 4.5,
    'zone.anterior.upper_limb.right': 4.5,
    'zone.anterior.lower_limb.left': 9.0,
    'zone.anterior.lower_limb.right': 9.0,
    // Posterior — 49.5
    'zone.posterior.head_neck.center': 4.5,
    'zone.posterior.upper_back.center': 6.5,
    'zone.posterior.lower_back.center': 6.5,
    'zone.posterior.gluteal.center': 5.0,
    'zone.posterior.upper_limb.left': 4.5,
    'zone.posterior.upper_limb.right': 4.5,
    'zone.posterior.lower_limb.left': 9.0,
    'zone.posterior.lower_limb.right': 9.0,
  };

  /// Whether these weights may be used for a patient of this age.
  ///
  /// Adolescents are close enough to adult proportions to be treated as
  /// such; below that they are not.
  static bool appliesTo(MciAgeBand band) =>
      band == MciAgeBand.adolescent ||
      band == MciAgeBand.adult ||
      band == MciAgeBand.elderly;

  /// The Rule of Nines weight carried by one fine region.
  ///
  /// Its zone's clinical weight, apportioned by the region's share of the
  /// zone's drawn area. A hand is a small part of an arm's 4.5, and that
  /// division is geometric rather than clinical — see [BodyRegion.areaShare].
  static double weightOf(String regionCode) {
    final region = BodyRegions.byCode(regionCode);
    if (region == null) return 0;
    if (region.isCoarse) return zoneWeights[region.code] ?? 0;
    final zoneWeight = zoneWeights[region.parentCode] ?? 0;
    return zoneWeight * region.areaShare;
  }

  /// Percent TBSA across [injuries], counting only shaded areas.
  ///
  /// An injury recorded without an area has no extent — 'Chest: Blast /
  /// Burn' says nothing about how much of the chest — so it contributes
  /// nothing here rather than being guessed at. Anything over 100 is clamped;
  /// overlapping areas are each counted, which can only overstate.
  static double percentOf(Iterable<AnatomicalInjury> injuries) {
    var total = 0.0;
    for (final injury in injuries) {
      final area = injury.area;
      if (area == null) continue;
      area.coverage.forEach((regionCode, fraction) {
        total += weightOf(regionCode) * fraction.clamp(0.0, 1.0);
      });
    }
    return total.clamp(0.0, 100.0);
  }

  /// Whether anything in [injuries] carries the extent a TBSA needs.
  static bool hasShadedArea(Iterable<AnatomicalInjury> injuries) =>
      injuries.any((i) => i.area != null && i.area!.coverage.isNotEmpty);
}
