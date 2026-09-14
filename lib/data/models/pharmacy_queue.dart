import 'clinical_action_models.dart';
import 'clinical_service.dart';
import 'drug_product.dart';

// The pharmacy portal's work queue (docs/pharmacy-portal-design.md §4): every
// live prescription in the hospital, and stopped ones with stock still on the
// ward, with the patient, where they are, the formulary product, the
// pharmacy's check and the ward supply. Pure functions over what the app
// already streams, so the portal and its tests share one definition.

/// The queue's filter chips.
enum PharmacyQueueFilter {
  all('All'),
  needsVerification('Needs verification'),
  queried('Queried'),
  needsSupply('Needs supply'),
  toReturn('To return'),
  urgent('Urgent'),
  notInFormulary('Not in formulary'),
  controlled('Controlled & high alert');

  final String label;

  const PharmacyQueueFilter(this.label);
}

/// One order in the queue.
class PharmacyQueueItem {
  final MedicationOrder order;
  final String patientName;
  final ClinicalService? encounter;
  final DrugProduct? product;

  /// The ward supply as it stood when the queue was built.
  final SupplyState supplyState;

  const PharmacyQueueItem({
    required this.order,
    required this.patientName,
    this.encounter,
    this.product,
    this.supplyState = SupplyState.none,
  });

  /// 0 emergency, 1 stat (or a one-time dose), 2 urgent, 3 routine; 4 a
  /// stopped order whose stock is waiting to come back.
  int get priorityRank {
    if (!order.isLive) return 4;
    switch (order.priority) {
      case ActionPriority.emergency:
        return 0;
      case ActionPriority.stat:
        return 1;
      case ActionPriority.urgent:
        return order.isStat ? 1 : 2;
      case ActionPriority.routine:
        return order.isStat ? 1 : 3;
    }
  }

  bool get isUrgent => priorityRank < 3;

  /// The badge for an urgent order, e.g. "STAT"; null otherwise.
  String? get priorityLabel => switch (priorityRank) {
        0 => 'EMERGENCY',
        1 => 'STAT',
        2 => 'URGENT',
        _ => null,
      };

  bool get isInFormulary => order.drugProductId != null;
  bool get isControlled => product?.isControlled ?? false;
  bool get isHighAlert => product?.isHighAlert ?? false;
  bool get isOnHold => order.status == MedicationOrderStatus.onHold;

  bool get needsVerification => order.isLive && order.verificationStatus == VerificationStatus.pending;
  bool get isQueried => order.isLive && order.verificationStatus == VerificationStatus.queried;
  bool get isVerified => order.verificationStatus == VerificationStatus.verified;

  /// Waiting on the pharmacy's check: not yet checked, or queried.
  bool get awaitsPharmacy => needsVerification || isQueried;

  /// A live order with nothing on the ward, or a supply running out.
  bool get needsSupply => order.isLive && supplyState != SupplyState.ok;

  /// A stopped order with stock still on the ward.
  bool get toReturn => !order.isLive && (order.supply?.hasStock ?? false);

  /// A regimen change: a new order row that replaced an earlier one.
  bool get isChange => order.parentOrderId != null;

  /// "2 g · IV · Q24H".
  String get regimen => [
        '${order.dose} ${order.unit}'.trim(),
        order.route.trim(),
        order.frequency.trim(),
      ].where((s) => s.isNotEmpty).join(' · ');

  /// Where the patient is; see [PharmacyQueue.locationOf].
  String get location => PharmacyQueue.locationOf(encounter);
}

class PharmacyQueue {
  PharmacyQueue._();

  /// "Ward 3 · Bed 12" for an admission, else the kind of visit; empty when
  /// the encounter hasn't loaded.
  static String locationOf(ClinicalService? e) {
    if (e == null) return '';
    final ward = e.wardNumber?.trim() ?? '';
    final bed = e.bedNumber?.trim() ?? '';
    if (ward.isEmpty && bed.isEmpty) return e.type.displayName;
    return [if (ward.isNotEmpty) 'Ward $ward', if (bed.isNotEmpty) 'Bed $bed'].join(' · ');
  }

  /// "Ward 3", or the kind of visit: how the dispensing log groups.
  static String wardOf(ClinicalService? e) {
    if (e == null) return '';
    final ward = e.wardNumber?.trim() ?? '';
    return ward.isEmpty ? e.type.displayName : 'Ward $ward';
  }

  /// Whether [order] belongs in the pharmacy's queue: live, or stopped with
  /// stock on the ward; never a blood product, which is the blood bank's, nor
  /// a prescription, which is supplied once to take away, not kept on a ward.
  static bool isQueued(MedicationOrder order) =>
      !order.isPrescription &&
      (order.isLive || (order.supply?.hasStock ?? false)) &&
      order.therapyCategory.name != 'bloodProduct';

  /// The queue: queued [orders] resolved against the patients, encounters
  /// and formulary, with each supply judged at [now]. Most urgent first, and
  /// stopped orders with stock to return last; within a priority, orders
  /// waiting on the pharmacy's check before the others, then newest first.
  /// Orders written at the same moment (a committed plan) go by drug name,
  /// so the queue never reshuffles between rebuilds.
  static List<PharmacyQueueItem> build({
    required Iterable<MedicationOrder> orders,
    Map<String, String> patientNames = const {},
    Iterable<ClinicalService> encounters = const [],
    Iterable<DrugProduct> products = const [],
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final encounterById = {for (final e in encounters) e.id: e};
    final productById = {for (final p in products) p.id: p};
    final items = [
      for (final o in orders)
        if (isQueued(o))
          PharmacyQueueItem(
            order: o,
            patientName: patientNames[o.patientId] ?? 'Unknown patient',
            encounter: encounterById[o.encounterId],
            product: o.drugProductId == null ? null : productById[o.drugProductId],
            supplyState: o.supply?.stateAt(at) ?? SupplyState.none,
          ),
    ];
    items.sort((a, b) {
      if (a.priorityRank != b.priorityRank) return a.priorityRank.compareTo(b.priorityRank);
      if (a.awaitsPharmacy != b.awaitsPharmacy) return a.awaitsPharmacy ? -1 : 1;
      final byTime = b.order.createdAt.compareTo(a.order.createdAt);
      if (byTime != 0) return byTime;
      final byName = a.order.medicationName.toLowerCase().compareTo(b.order.medicationName.toLowerCase());
      return byName != 0 ? byName : a.order.id.compareTo(b.order.id);
    });
    return items;
  }

  static bool matches(PharmacyQueueItem item, PharmacyQueueFilter filter) {
    switch (filter) {
      case PharmacyQueueFilter.all:
        return true;
      case PharmacyQueueFilter.needsVerification:
        return item.needsVerification;
      case PharmacyQueueFilter.queried:
        return item.isQueried;
      case PharmacyQueueFilter.needsSupply:
        return item.needsSupply;
      case PharmacyQueueFilter.toReturn:
        return item.toReturn;
      case PharmacyQueueFilter.urgent:
        return item.isUrgent;
      case PharmacyQueueFilter.notInFormulary:
        return !item.isInFormulary;
      case PharmacyQueueFilter.controlled:
        return item.isControlled || item.isHighAlert;
    }
  }

  /// [items] narrowed by [filter] and by [query] against the drug, the
  /// patient, where they are and their ICRC id.
  static List<PharmacyQueueItem> apply(
    List<PharmacyQueueItem> items, {
    PharmacyQueueFilter filter = PharmacyQueueFilter.all,
    String query = '',
  }) {
    final q = query.trim().toLowerCase();
    return [
      for (final item in items)
        if (matches(item, filter) &&
            (q.isEmpty ||
                [
                  item.order.medicationName,
                  item.order.genericName ?? '',
                  item.patientName,
                  item.location,
                  item.encounter?.icrcId ?? '',
                ].any((s) => s.toLowerCase().contains(q))))
          item,
    ];
  }

  /// How many of [items] each filter chip would show.
  static Map<PharmacyQueueFilter, int> counts(List<PharmacyQueueItem> items) => {
        for (final f in PharmacyQueueFilter.values) f: items.where((i) => matches(i, f)).length,
      };
}
