import 'clinical_action_models.dart';
import 'clinical_service.dart';
import 'drug_product.dart';

// The pharmacy portal's work queue (docs/pharmacy-portal-design.md §4): every
// live prescription in the hospital, with the patient, where they are, and
// the formulary product it names. Pure functions over what the app already
// streams, so the portal and its tests share one definition of "queued".

/// The queue's filter chips.
enum PharmacyQueueFilter {
  all('All'),
  needsVerification('Needs verification'),
  queried('Queried'),
  urgent('Urgent'),
  notInFormulary('Not in formulary'),
  controlled('Controlled & high alert');

  final String label;

  const PharmacyQueueFilter(this.label);
}

/// One prescription in the queue.
class PharmacyQueueItem {
  final MedicationOrder order;
  final String patientName;
  final ClinicalService? encounter;
  final DrugProduct? product;

  const PharmacyQueueItem({
    required this.order,
    required this.patientName,
    this.encounter,
    this.product,
  });

  /// 0 emergency, 1 stat (or a one-time dose), 2 urgent, 3 routine.
  int get priorityRank {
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

  /// The badge for an urgent order, e.g. "STAT"; null for a routine one.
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

  bool get needsVerification => order.verificationStatus == VerificationStatus.pending;
  bool get isQueried => order.verificationStatus == VerificationStatus.queried;
  bool get isVerified => order.verificationStatus == VerificationStatus.verified;

  /// Waiting on the pharmacy: not yet checked, or queried and not resolved.
  bool get awaitsPharmacy => needsVerification || isQueried;

  /// A regimen change: a new order row that replaced an earlier one.
  bool get isChange => order.parentOrderId != null;

  /// "2 g · IV · Q24H".
  String get regimen => [
        '${order.dose} ${order.unit}'.trim(),
        order.route.trim(),
        order.frequency.trim(),
      ].where((s) => s.isNotEmpty).join(' · ');

  /// Where the patient is: "Ward 3 · Bed 12" for an admission, else the kind
  /// of visit; empty when the encounter hasn't loaded.
  String get location {
    final e = encounter;
    if (e == null) return '';
    final ward = e.wardNumber?.trim() ?? '';
    final bed = e.bedNumber?.trim() ?? '';
    if (ward.isEmpty && bed.isEmpty) return e.type.displayName;
    return [if (ward.isNotEmpty) 'Ward $ward', if (bed.isNotEmpty) 'Bed $bed'].join(' · ');
  }
}

class PharmacyQueue {
  PharmacyQueue._();

  /// Whether [order] belongs in the pharmacy's queue: live (active or on
  /// hold), and not a blood product, which is the blood bank's.
  static bool isQueued(MedicationOrder order) =>
      (order.status == MedicationOrderStatus.active || order.status == MedicationOrderStatus.onHold) &&
      order.therapyCategory.name != 'bloodProduct';

  /// The queue: queued [orders] resolved against the patients, encounters
  /// and formulary. Most urgent first; within a priority, orders waiting on
  /// the pharmacy before those it has dealt with, then newest first. Orders
  /// written at the same moment (a committed plan) go by drug name, so the
  /// queue never reshuffles between rebuilds.
  static List<PharmacyQueueItem> build({
    required Iterable<MedicationOrder> orders,
    Map<String, String> patientNames = const {},
    Iterable<ClinicalService> encounters = const [],
    Iterable<DrugProduct> products = const [],
  }) {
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
