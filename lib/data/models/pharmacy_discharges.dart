import 'package:intl/intl.dart';

import 'clinical_action_models.dart';
import 'clinical_service.dart';
import 'drug_product.dart';
import 'pharmacy_queue.dart';
import 'pharmacy_stock.dart' show stockQty;
import 'prescription.dart';
import 'prescription_sheet.dart';

// Take-home medicines (docs/pharmacy-portal-design.md §5, phase 5): the
// patients the pharmacy should supply before they leave, built from their
// disposition orders, their live prescriptions and the take-home supplies
// already given. Pure functions, shared by the portal and its tests.

String _fmtQty(double v) => stockQty(v);

/// Dispositions that send a patient out of hospital, and so may need
/// medicines to take away. Admission, transfer and death do not.
const kTakeHomeDispositions = <EncounterDisposition>{
  EncounterDisposition.dischargeHome,
  EncounterDisposition.leftAgainstMedicalAdvice,
  EncounterDisposition.referToHospital,
  EncounterDisposition.scheduleOpd,
};

/// One of the patient's prescriptions, and what has been given to take home.
class TakeHomeLine {
  final MedicationOrder order;
  final DrugProduct? product;

  /// Take-home dispense events for [order], oldest first.
  final List<DispenseEvent> supplies;

  const TakeHomeLine({required this.order, this.product, this.supplies = const []});

  /// The whole course, when it can be worked out (PrescriptionQuantity).
  PrescriptionQuantity? get needed => PrescriptionQuantity.estimate(order, product);

  /// Something has been given.
  bool get hasSupply => supplies.isNotEmpty;

  /// The whole course has been given, or, when the course cannot be worked
  /// out, something has. Any supply at all used to count: 7 of 21 capsules
  /// read as supplied.
  bool get isSupplied {
    if (!hasSupply) return false;
    final n = needed;
    return n == null || n.unit.trim().toLowerCase() != unit.trim().toLowerCase() || quantity >= n.quantity - 1e-9;
  }

  /// Some of the course has been given, not all of it.
  bool get isPartlySupplied => hasSupply && !isSupplied;

  double get quantity => supplies.fold(0.0, (sum, e) => sum + e.quantity);

  String get unit => supplies.isEmpty ? '' : supplies.last.unit;

  /// The days the supplies cover, when they say.
  int? get days {
    final covered = supplies.map((e) => e.daysSupply).whereType<int>();
    return covered.isEmpty ? null : covered.reduce((a, b) => a + b);
  }

  /// Whether the patient or carer was counselled with a supply.
  bool get counselled => supplies.any((e) => e.counselled ?? false);

  /// "Supplied 14 tablet for 7 days", "Supplied 7 of 21 capsule", or "Not
  /// supplied".
  String get suppliedLabel {
    if (!hasSupply) return 'Not supplied';
    final n = needed;
    if (isPartlySupplied && n != null) return 'Supplied ${_fmtQty(quantity)} of ${_fmtQty(n.quantity)} $unit';
    final d = days;
    return 'Supplied ${_fmtQty(quantity)} $unit${d == null ? '' : ' for $d day${d == 1 ? '' : 's'}'}';
  }

  /// "1000 mg · PO · Q6H".
  String get regimen => [
        '${order.dose} ${order.unit}'.trim(),
        order.route.trim(),
        order.frequency.trim(),
      ].where((s) => s.isNotEmpty).join(' · ');
}

/// A patient ordered out of hospital, or just gone, and their take-home
/// medicines.
class PharmacyDischarge {
  final DispositionActionOrder disposition;
  final String patientName;
  final ClinicalService? encounter;
  final List<TakeHomeLine> lines;

  /// How long after leaving a patient still shows, for a supply given at
  /// the door and recorded afterwards.
  static const recentWindow = Duration(hours: 72);

  const PharmacyDischarge({
    required this.disposition,
    required this.patientName,
    this.encounter,
    this.lines = const [],
  });

  bool get isOpen => disposition.isOpen;

  DateTime? get leftAt => disposition.executedAt;

  /// The prescriber's take-home list, as written on the order (or as
  /// confirmed when the discharge was carried out).
  List<String> get prescribed =>
      disposition.execution?.takeHomeMedications ?? disposition.takeHomeMedications ?? const [];

  int get suppliedCount => lines.where((l) => l.isSupplied).length;

  String get location => PharmacyQueue.locationOf(encounter);

  /// Whether [d] belongs on the pharmacy's list at [now]: a go-home
  /// disposition that is open, or was carried out within [recentWindow].
  static bool isRelevant(DispositionActionOrder d, DateTime now) {
    if (!kTakeHomeDispositions.contains(d.disposition)) return false;
    if (d.isOpen) return true;
    final status = d.status.toLowerCase();
    final at = d.executedAt;
    return (status == 'executed' || status == 'completed') && at != null && now.difference(at) <= recentWindow;
  }

  /// The patients to supply: open go-home orders first (soonest first),
  /// then those who have left (most recent first). Each lists the visit's
  /// live prescriptions, and any stopped one that was given to take home;
  /// blood products are the blood bank's.
  static List<PharmacyDischarge> build({
    required Iterable<DispositionActionOrder> dispositions,
    Iterable<MedicationOrder> orders = const [],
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

    final result = <PharmacyDischarge>[];
    for (final d in dispositions) {
      if (!isRelevant(d, now)) continue;
      final visit = [
        for (final o in orders)
          if (o.encounterId == d.encounterId && o.therapyCategory.name != 'bloodProduct') o,
      ];
      // A visit with prescriptions says what goes home: the ones the
      // pharmacy supplies, not doses given here nor those filled outside. A
      // visit from before prescriptions lists its live orders, as it did.
      // Anything already supplied to take home stays either way.
      final prescribes = visit.any((o) => o.isPrescription);
      bool goesHome(MedicationOrder o) {
        if (takeHomes.containsKey(o.id)) return true;
        if (!o.isLive) return false;
        return !prescribes || (o.isPrescription && o.supplySource != PrescriptionSupply.outside);
      }

      final lines = [
        for (final o in visit)
          if (goesHome(o))
            TakeHomeLine(
              order: o,
              product: o.drugProductId == null ? null : productById[o.drugProductId],
              supplies: takeHomes[o.id] ?? const [],
            ),
      ]..sort((a, b) => a.order.medicationName.toLowerCase().compareTo(b.order.medicationName.toLowerCase()));
      result.add(PharmacyDischarge(
        disposition: d,
        patientName: patientNames[d.patientId] ?? 'Unknown patient',
        encounter: encounterById[d.encounterId],
        lines: lines,
      ));
    }
    result.sort((a, b) {
      if (a.isOpen != b.isOpen) return a.isOpen ? -1 : 1;
      if (a.isOpen) {
        final ad = a.disposition.scheduledDate ?? a.disposition.createdAt;
        final bd = b.disposition.scheduledDate ?? b.disposition.createdAt;
        return ad.compareTo(bd);
      }
      return (b.leftAt ?? now).compareTo(a.leftAt ?? now);
    });
    return result;
  }

  /// The list the patient takes away: what was supplied and how to take
  /// it, what the prescriber listed, and what the pharmacy did not supply.
  String takeHomeText({required DateTime printedAt}) {
    final supplied = lines.where((l) => l.hasSupply).toList();
    final notSupplied = lines.where((l) => !l.hasSupply).toList();
    String batch(TakeHomeLine l) {
      final last = l.supplies.last;
      if (last.batchNumber == null) return '';
      final exp = last.expiryDate == null ? '' : ', exp ${DateFormat('MM/yyyy').format(last.expiryDate!)}';
      return ' (batch ${last.batchNumber}$exp)';
    }

    return [
      'Take-home medicines',
      [patientName, if (location.isNotEmpty) location, disposition.disposition.displayName].join(' · '),
      'Prepared ${DateFormat('d MMM yyyy HH:mm').format(printedAt)}',
      '',
      if (supplied.isEmpty)
        'Nothing has been supplied to take home.'
      else
        for (final l in supplied) ...[
          // In words a patient can follow, not the prescriber's shorthand.
          '- ${l.order.medicationName}: ${PrescriptionSheet.howToTake(l.order)}. ${l.suppliedLabel}${batch(l)}.',
          if (l.order.instructions != null && l.order.instructions!.trim().isNotEmpty)
            '  ${l.order.instructions!.trim()}',
        ],
      if (prescribed.isNotEmpty) ...['', 'On the discharge order:', for (final m in prescribed) '- $m'],
      if (notSupplied.isNotEmpty) ...[
        '',
        'Not supplied by the pharmacy:',
        for (final l in notSupplied) '- ${l.order.medicationName}: ${PrescriptionSheet.howToTake(l.order)}',
      ],
    ].join('\n');
  }
}
