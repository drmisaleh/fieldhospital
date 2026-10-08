import 'clinical_action_models.dart';
import 'clinical_service.dart';
import 'drug_product.dart';
import 'pharmacy_discharges.dart';
import 'pharmacy_queue.dart';

// Prescriptions for the pharmacy to supply: medicines prescribed to take
// home, from an OPD visit or at discharge, that the hospital pharmacy (not
// one outside) supplies once, as a take-home dispense. Pure functions,
// shared by the portal and its tests.

/// One visit's pharmacy-supplied prescriptions, and what has been given.
class PharmacyPrescriptionVisit {
  final String encounterId;
  final String patientName;
  final ClinicalService? encounter;
  final List<TakeHomeLine> lines;

  /// How long a supplied prescription still shows: long enough to see what
  /// went out, and to record a supply given at the door afterwards.
  static const recentWindow = Duration(hours: 72);

  const PharmacyPrescriptionVisit({
    required this.encounterId,
    required this.patientName,
    this.encounter,
    this.lines = const [],
  });

  int get suppliedCount => lines.where((l) => l.isSupplied).length;

  /// Something here still waits to be supplied.
  bool get isWaiting => lines.any((l) => !l.isSupplied);

  String get location => PharmacyQueue.locationOf(encounter);

  /// When the newest of these was prescribed.
  DateTime get prescribedAt =>
      lines.map((l) => l.order.createdAt).reduce((a, b) => a.isAfter(b) ? a : b);

  /// Whether [order] is a prescription the hospital pharmacy supplies.
  static bool isSuppliedHere(MedicationOrder order) =>
      order.isPrescription && order.supplySource != PrescriptionSupply.outside;

  /// The visits with prescriptions to supply: live ones not yet supplied,
  /// and those supplied within [recentWindow]. Visits still waiting come
  /// first, then the most recently prescribed; within a visit, by drug name.
  static List<PharmacyPrescriptionVisit> build({
    required Iterable<MedicationOrder> orders,
    Iterable<DispenseEvent> events = const [],
    Map<String, String> patientNames = const {},
    Iterable<ClinicalService> encounters = const [],
    Iterable<DrugProduct> products = const [],
    required DateTime now,
  }) {
    final encounterById = {for (final e in encounters) e.id: e};
    final productById = {for (final p in products) p.id: p};
    final takeHomes = <String, List<DispenseEvent>>{};
    for (final e in events) {
      if (e.kind == DispenseKind.takeHome) takeHomes.putIfAbsent(e.medicationOrderId, () => []).add(e);
    }
    for (final list in takeHomes.values) {
      list.sort((a, b) => a.dispensedAt.compareTo(b.dispensedAt));
    }

    final byVisit = <String, List<TakeHomeLine>>{};
    for (final o in orders) {
      if (!isSuppliedHere(o)) continue;
      final supplies = takeHomes[o.id] ?? const <DispenseEvent>[];
      final line = TakeHomeLine(
        order: o,
        product: o.drugProductId == null ? null : productById[o.drugProductId],
        supplies: supplies,
      );
      // Waiting until the whole course has gone, not the first of it.
      final waiting = !line.isSupplied && o.isLive;
      final recent = supplies.isNotEmpty && now.difference(supplies.last.dispensedAt) <= recentWindow;
      if (!waiting && !recent) continue;
      byVisit.putIfAbsent(o.encounterId, () => []).add(line);
    }

    final result = [
      for (final entry in byVisit.entries)
        PharmacyPrescriptionVisit(
          encounterId: entry.key,
          patientName: patientNames[entry.value.first.order.patientId] ?? 'Unknown patient',
          encounter: encounterById[entry.key],
          lines: entry.value
            ..sort((a, b) => a.order.medicationName.toLowerCase().compareTo(b.order.medicationName.toLowerCase())),
        ),
    ];
    result.sort((a, b) {
      if (a.isWaiting != b.isWaiting) return a.isWaiting ? -1 : 1;
      return b.prescribedAt.compareTo(a.prescribedAt);
    });
    return result;
  }
}
