import 'clinical_action_models.dart';
import 'clinical_service.dart';
import 'drug.dart';
import 'drug_daily_total.dart';
import 'drug_product.dart';
import 'er_room.dart';
import 'ward.dart';

// The pharmacy portal's work queue (docs/pharmacy-portal-design.md §4): every
// live prescription in the hospital, and stopped ones with stock still on the
// ward, with the patient, where they are, the formulary product, the
// pharmacy's check and the ward supply, grouped by place and then by patient.
// Pure functions over what the app already streams, so the portal and its
// tests share one definition.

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

/// What kind of place a patient is in; when two places are equally urgent
/// the queue lists them in this order.
enum PharmacyPlaceKind { ward, emergency, outpatients, unknown }

/// Where an order is supplied to: a ward, an ER room or a clinic. The queue
/// groups by it because the pharmacy supplies places, not teams; a
/// Maternity patient on the Female Ward is the Female Ward's delivery.
class PharmacyPlace {
  /// Two encounters in the same place share it.
  final String key;
  final String name;
  final PharmacyPlaceKind kind;

  const PharmacyPlace({required this.key, required this.name, required this.kind});

  static const unknown = PharmacyPlace(key: '', name: 'Unknown location', kind: PharmacyPlaceKind.unknown);

  @override
  bool operator ==(Object other) => other is PharmacyPlace && other.key == key;

  @override
  int get hashCode => key.hashCode;

  @override
  String toString() => name;
}

/// Names the place an encounter is in from the wards and ER rooms the app
/// already streams. Without them it still names a place, from the text the
/// encounter carries.
class PharmacyPlaces {
  final List<Ward> _wards;
  final Map<String, ErRoom> _rooms;

  PharmacyPlaces({Iterable<Ward> wards = const [], Iterable<ErRoom> erRooms = const []})
      : _wards = wards.toList(),
        _rooms = {for (final r in erRooms) r.id: r};

  static final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', caseSensitive: false);
  static final _saysWard = RegExp(r'\bward\b', caseSensitive: false);

  PharmacyPlace of(ClinicalService? e) {
    if (e == null) return PharmacyPlace.unknown;
    switch (e.type) {
      case ServiceType.admission:
        for (final w in _wards) {
          if (e.isOnWard(w)) return PharmacyPlace(key: 'ward:${w.id}', name: w.name.trim(), kind: PharmacyPlaceKind.ward);
        }
        // encounters.ward_number holds the ward's name on most paths, its id
        // on some, and a bare number in older rows: "Surgical Ward" is not
        // "Ward Surgical Ward", and an id is never shown.
        final text = e.wardNumber?.trim() ?? '';
        if (text.isEmpty) {
          return const PharmacyPlace(key: 'ward:', name: 'Admitted, no ward', kind: PharmacyPlaceKind.ward);
        }
        return PharmacyPlace(
          key: 'ward:${text.toLowerCase()}',
          name: _uuid.hasMatch(text) ? 'Unlisted ward' : (_saysWard.hasMatch(text) ? text : 'Ward $text'),
          kind: PharmacyPlaceKind.ward,
        );
      case ServiceType.er:
        final room = _rooms[e.erRoomId];
        return room == null
            ? const PharmacyPlace(key: 'er:', name: 'Emergency', kind: PharmacyPlaceKind.emergency)
            : PharmacyPlace(key: 'er:${room.id}', name: 'Emergency · ${room.name.trim()}', kind: PharmacyPlaceKind.emergency);
      case ServiceType.opd:
        final clinic = e.clinicName?.trim() ?? '';
        return clinic.isEmpty
            ? const PharmacyPlace(key: 'opd:', name: 'Outpatients', kind: PharmacyPlaceKind.outpatients)
            : PharmacyPlace(
                key: 'opd:${e.clinicId ?? clinic.toLowerCase()}',
                name: 'Outpatients · $clinic',
                kind: PharmacyPlaceKind.outpatients,
              );
    }
  }
}

/// One order in the queue.
class PharmacyQueueItem {
  final MedicationOrder order;
  final String patientName;
  final ClinicalService? encounter;
  final DrugProduct? product;

  /// Where the patient is, which the queue groups by.
  final PharmacyPlace place;

  /// The ward supply as it stood when the queue was built.
  final SupplyState supplyState;

  const PharmacyQueueItem({
    required this.order,
    required this.patientName,
    this.encounter,
    this.product,
    this.place = PharmacyPlace.unknown,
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

  /// Where the patient is, e.g. "Surgical Ward · Bed 12"; empty when the
  /// encounter hasn't loaded.
  String get location => PharmacyQueue._locationIn(place, encounter);

  /// The bed, empty when there is none.
  String get bed => encounter?.bedNumber?.trim() ?? '';
}

/// What a group of orders is waiting for, for a place's or a patient's
/// header.
class PharmacyQueueTally {
  final int urgent;
  final int toVerify;
  final int queried;
  final int needsSupply;
  final int toReturn;

  const PharmacyQueueTally({
    this.urgent = 0,
    this.toVerify = 0,
    this.queried = 0,
    this.needsSupply = 0,
    this.toReturn = 0,
  });

  factory PharmacyQueueTally.of(Iterable<PharmacyQueueItem> items) {
    var urgent = 0, toVerify = 0, queried = 0, needsSupply = 0, toReturn = 0;
    for (final i in items) {
      if (i.order.isLive && i.priorityRank <= 1) urgent++;
      if (i.needsVerification) toVerify++;
      if (i.isQueried) queried++;
      if (i.needsSupply) needsSupply++;
      if (i.toReturn) toReturn++;
    }
    return PharmacyQueueTally(
      urgent: urgent,
      toVerify: toVerify,
      queried: queried,
      needsSupply: needsSupply,
      toReturn: toReturn,
    );
  }
}

/// One patient's orders in one visit, most urgent first.
class PharmacyPatientGroup {
  final String encounterId;
  final String patientId;
  final String patientName;
  final ClinicalService? encounter;
  final List<PharmacyQueueItem> items;

  /// The drugs these orders together give more of in 24 hours than the
  /// drug's ceiling across all its forms.
  final List<DrugDailyTotal> overCeiling;

  const PharmacyPatientGroup({
    required this.encounterId,
    required this.patientId,
    required this.patientName,
    this.encounter,
    required this.items,
    this.overCeiling = const [],
  });

  /// Whether [item] is an order of a drug these orders give too much of.
  bool isOverCeiling(PharmacyQueueItem item) =>
      overCeiling.any((t) => t.counted.any((c) => c.$1.id == item.order.id));

  String get bed => encounter?.bedNumber?.trim() ?? '';

  PharmacyQueueTally get tally => PharmacyQueueTally.of(items);
}

/// One place's patients: the most urgent first, then by bed.
class PharmacyPlaceGroup {
  final PharmacyPlace place;
  final List<PharmacyPatientGroup> patients;

  const PharmacyPlaceGroup({required this.place, required this.patients});

  Iterable<PharmacyQueueItem> get items => patients.expand((p) => p.items);

  int get orderCount => patients.fold(0, (n, p) => n + p.items.length);

  PharmacyQueueTally get tally => PharmacyQueueTally.of(items);
}

class PharmacyQueue {
  PharmacyQueue._();

  /// "Surgical Ward · Bed 12", "Emergency · Red" or "Outpatients"; empty
  /// when the encounter hasn't loaded. [places] names the ward from its id.
  static String locationOf(ClinicalService? e, [PharmacyPlaces? places]) =>
      _locationIn((places ?? PharmacyPlaces()).of(e), e);

  static String _locationIn(PharmacyPlace place, ClinicalService? e) {
    if (e == null) return '';
    final bed = e.bedNumber?.trim() ?? '';
    return [place.name, if (bed.isNotEmpty) 'Bed $bed'].join(' · ');
  }

  /// The place without the bed: how the dispensing log and the
  /// consumption report group; empty when the encounter hasn't loaded.
  static String wardOf(ClinicalService? e, [PharmacyPlaces? places]) =>
      e == null ? '' : (places ?? PharmacyPlaces()).of(e).name;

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
    PharmacyPlaces? places,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final placeOf = places ?? PharmacyPlaces();
    final encounterById = {for (final e in encounters) e.id: e};
    final productById = {for (final p in products) p.id: p};
    final items = [
      for (final o in orders)
        if (isQueued(o))
          PharmacyQueueItem(
            order: o,
            patientName: patientNames[o.patientId] ?? 'Unknown patient',
            encounter: encounterById[o.encounterId],
            place: placeOf.of(encounterById[o.encounterId]),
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
  /// patient, where they are and their visit ID.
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
                  item.encounter?.visitId ?? '',
                ].any((s) => s.toLowerCase().contains(q))))
          item,
    ];
  }

  /// How many of [items] each filter chip would show.
  static Map<PharmacyQueueFilter, int> counts(List<PharmacyQueueItem> items) => {
        for (final f in PharmacyQueueFilter.values) f: items.where((i) => matches(i, f)).length,
      };

  /// How urgent a group is: its most urgent order's priority, then whether
  /// anything in it waits on the pharmacy's check.
  static (int, int) _urgency(Iterable<PharmacyQueueItem> items) {
    var rank = 5;
    var waits = 1;
    for (final i in items) {
      if (i.priorityRank < rank) rank = i.priorityRank;
      if (i.awaitsPharmacy) waits = 0;
    }
    return (rank, waits);
  }

  static int _compareUrgency((int, int) a, (int, int) b) =>
      a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2);

  /// Beds in ward-round order: "2" before "10", and a patient without a bed
  /// after those with one.
  static int compareBeds(String a, String b) {
    if (a.isEmpty != b.isEmpty) return a.isEmpty ? 1 : -1;
    final na = int.tryParse(a), nb = int.tryParse(b);
    if (na != null && nb != null) return na.compareTo(nb);
    if (na != null || nb != null) return na != null ? -1 : 1;
    return a.toLowerCase().compareTo(b.toLowerCase());
  }

  /// [items] (as [build] sorted them) by place, then by patient visit. A
  /// place, and a patient within it, goes by its most urgent order and then
  /// by whether anything waits on the pharmacy's check; equally urgent
  /// places go wards first, then by name, and equally urgent patients by
  /// bed, then by name. Orders keep [build]'s order. With [drugs], a
  /// patient's orders are added up against each drug's 24-hour ceiling -
  /// all of them, from [everything] when [items] is a filtered view of it,
  /// so a filter never hides part of a total.
  static List<PharmacyPlaceGroup> group(
    List<PharmacyQueueItem> items, {
    Iterable<Drug> drugs = const [],
    Iterable<DrugProduct> products = const [],
    List<PharmacyQueueItem>? everything,
  }) {
    final ordersByVisit = <String, List<MedicationOrder>>{};
    if (drugs.isNotEmpty) {
      for (final i in everything ?? items) {
        (ordersByVisit[i.order.encounterId] ??= []).add(i.order);
      }
    }
    final byPlace = <PharmacyPlace, Map<String, List<PharmacyQueueItem>>>{};
    for (final i in items) {
      (byPlace.putIfAbsent(i.place, () => {})[i.order.encounterId] ??= []).add(i);
    }
    final groups = [
      for (final entry in byPlace.entries)
        PharmacyPlaceGroup(
          place: entry.key,
          patients: [
            for (final visit in entry.value.values)
              PharmacyPatientGroup(
                encounterId: visit.first.order.encounterId,
                patientId: visit.first.order.patientId,
                patientName: visit.first.patientName,
                encounter: visit.first.encounter,
                items: visit,
                overCeiling: drugs.isEmpty
                    ? const []
                    : DrugDailyTotal.overAll(
                        ordersByVisit[visit.first.order.encounterId] ?? const [],
                        drugs: drugs,
                        products: products,
                      ),
              ),
          ]..sort((a, b) {
              final byUrgency = _compareUrgency(_urgency(a.items), _urgency(b.items));
              if (byUrgency != 0) return byUrgency;
              final byBed = compareBeds(a.bed, b.bed);
              if (byBed != 0) return byBed;
              final byName = a.patientName.toLowerCase().compareTo(b.patientName.toLowerCase());
              return byName != 0 ? byName : a.encounterId.compareTo(b.encounterId);
            }),
        ),
    ];
    groups.sort((a, b) {
      final byUrgency = _compareUrgency(_urgency(a.items), _urgency(b.items));
      if (byUrgency != 0) return byUrgency;
      if (a.place.kind != b.place.kind) return a.place.kind.index.compareTo(b.place.kind.index);
      final byName = a.place.name.toLowerCase().compareTo(b.place.name.toLowerCase());
      return byName != 0 ? byName : a.place.key.compareTo(b.place.key);
    });
    return groups;
  }
}
