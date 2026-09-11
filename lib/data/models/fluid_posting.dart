import 'fluid_record.dart';
import 'medication_models.dart';

/// Where a medication order's volume lands in the fluid balance, and how
/// much a dose puts in (docs/fluid-therapy-design.md §7.1).
///
/// The database does the same in fluid_balance_category and
/// discrete_dose_volume_ml (20260911160000_fluid_balance_posting.sql);
/// MockDatabaseService uses this.
class FluidPosting {
  FluidPosting._();

  static final RegExp _plainNumber = RegExp(r'^[0-9]+(\.[0-9]+)?$');

  /// The balance category an order's volume is charted under.
  static FluidCategory categoryFor(MedicationOrder order) {
    switch (order.therapyCategory) {
      case TherapyCategory.bloodProduct:
        return FluidCategory.bloodProduct;
      case TherapyCategory.ivFluid:
        return order.fluidProfile?.fluidClass == FluidClass.parenteralNutrition
            ? FluidCategory.parenteralNutrition
            : FluidCategory.ivFluid;
      case TherapyCategory.medication:
        return FluidCategory.medicationFluid;
    }
  }

  static bool isContinuous(MedicationOrder order) =>
      order.schedule.kind == ScheduleKind.continuous;

  /// The volume a one-off or scheduled dose puts into the patient, or null
  /// when it puts none in that the balance can count.
  ///
  /// Continuous infusions are counted by their infusion events and the
  /// hourly count instead. A fluid or blood dose counts its dose when that
  /// is in mL; a drug counts only the fluid it is given in
  /// ([MedicationOrder.diluentVolumeMl]). Only doses that were given count.
  static double? discreteVolumeMl(
    MedicationOrder order,
    MedicationAdministrationRecord mar,
  ) {
    // A bolus or blood unit's start isn't a dose: its completion (or a
    // reaction) puts the volume in.
    if (isContinuous(order) ||
        !mar.status.countsAsAdministered ||
        mar.eventType == 'bolusStart' ||
        mar.eventType == 'transfusionStart') {
      return null;
    }
    double? volume = mar.volumeMl;
    if (volume == null) {
      if (order.therapyCategory != TherapyCategory.medication) {
        final unit = (mar.administeredDoseUnit ?? order.unit).trim().toLowerCase();
        final amount = (mar.doseGiven ?? order.dose).trim();
        if (unit == 'ml' && _plainNumber.hasMatch(amount)) {
          volume = double.parse(amount);
        }
      } else {
        volume = order.diluentVolumeMl;
      }
    }
    return volume != null && volume > 0 ? volume : null;
  }

  /// The fluid balance entry for [volume] mL of [order] — linked to the MAR
  /// record [administrationId] when a MAR event gave it, and covering
  /// [coversFrom]..[coversTo] for a continuous infusion.
  static FluidRecord entry(
    MedicationOrder order, {
    required double volume,
    required DateTime timestamp,
    required bool continuous,
    String? administrationId,
    DateTime? coversFrom,
    DateTime? coversTo,
    String? recordedById,
  }) {
    final isDrug = order.therapyCategory == TherapyCategory.medication;
    return FluidRecord(
      id: '',
      patientId: order.patientId,
      encounterId: order.encounterId,
      timestamp: timestamp,
      direction: FluidDirection.input,
      category: categoryFor(order),
      volume: volume,
      notes: isDrug && !continuous
          ? '${order.medicationName} (diluent)'
          : order.medicationName,
      recordedById: recordedById,
      medicationOrderId: order.id,
      medicationAdministrationId: administrationId,
      source: order.therapyCategory == TherapyCategory.bloodProduct
          ? FluidRecordSource.transfusion
          : (continuous ? FluidRecordSource.infusion : FluidRecordSource.mar),
      fluidClass: order.fluidProfile?.fluidClass.name,
      coversFrom: coversFrom,
      coversTo: coversTo,
      createdAt: DateTime.now(),
    );
  }
}
