import 'fluid_calculators.dart';
import 'fluid_therapy.dart';

// The fluid and blood shortcuts on the ER and MCI order panels.
//
// They used to write free text: two units of O-negative as a "medication"
// with no blood product behind it, the massive transfusion protocol as a
// laboratory test, a litre of saline the fluid balance never counted, and
// Parkland as a medication with its arithmetic in the dose field. None of it
// reached the blood bank or the fluid chart, and none of it was checked -
// not consent for blood, not the burn's time. Each shortcut is now a draft
// the fluid form opens on, so it is checked and saved like any fluid order.

enum StatFluid {
  ringersBolus,
  salineBolus,
  emergencyONeg,
  massiveTransfusion;

  /// The draft the fluid form opens on. The prescriber completes what only
  /// they can say - consent and the reason for uncrossmatched blood - and
  /// the form refuses the order until they have.
  FluidOrderDraft draft([List<FluidProduct> products = FluidFormulary.builtIn]) {
    switch (this) {
      case StatFluid.ringersBolus:
        return _bolus(FluidFormulary.byName("Ringer's Lactate", products));
      case StatFluid.salineBolus:
        return _bolus(FluidFormulary.byName('0.9% Sodium Chloride', products));
      case StatFluid.emergencyONeg:
        final product = FluidFormulary.forComponent(BloodComponent.prbc, products);
        return FluidOrderDraft(
          purpose: FluidPurpose.transfusion,
          product: product,
          blood: BloodProductDetails(
            component: BloodComponent.prbc,
            units: 2,
            volumeMlPerUnit: product.volumesMl.isNotEmpty ? product.volumesMl.first : null,
            crossmatchStatus: CrossmatchStatus.emergencyUncrossmatchedONeg,
            aboRhRequirement: 'O RhD negative',
            indication: 'Haemorrhagic shock',
          ),
        );
      case StatFluid.massiveTransfusion:
        final product = FluidFormulary.forComponent(BloodComponent.prbc, products);
        return FluidOrderDraft(
          purpose: FluidPurpose.transfusion,
          product: product,
          blood: BloodProductDetails(
            component: BloodComponent.prbc,
            units: 4,
            volumeMlPerUnit: product.volumesMl.isNotEmpty ? product.volumesMl.first : null,
            indication: 'Massive haemorrhage',
            // Marks the draft as a pack; the form numbers it and releases
            // red cells, plasma and platelets together.
            mtpPack: 1,
          ),
        );
    }
  }

  /// A litre as fast as it will run: the ATLS first bolus, reassessed after.
  static FluidOrderDraft _bolus(FluidProduct? product) => FluidOrderDraft(
        purpose: FluidPurpose.bolus,
        product: product,
        volumeMl: 1000,
        durationMinutes: 30,
        reassessCriteria: 'MAP, heart rate, capillary refill, lung crackles',
      );
}

/// Parkland from the ER burns calculator: the extent it measured and the
/// weight typed beside it, which is a bedside figure and so marked estimated.
/// The time of the burn is left for the prescriber, because a wrong one moves
/// the whole first eight hours.
FluidOrderDraft parklandDraft({
  required double tbsaPercent,
  required double weightKg,
  List<FluidProduct> products = FluidFormulary.builtIn,
}) {
  return FluidOrderDraft(
    purpose: FluidPurpose.burnResuscitation,
    product: FluidFormulary.byName("Ringer's Lactate", products),
    tbsaPercent: tbsaPercent,
    weightKg: weightKg,
    weightEstimated: true,
    reassessCriteria: 'Urine output, peripheral perfusion, lactate',
  );
}
