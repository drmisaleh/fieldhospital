import 'blood_unit.dart';
import 'fluid_therapy.dart';

// What is on the shelf (docs/blood-bank-design.md §8, the blood_stock_summary
// view). Pure functions over the unit registry, so the portal and its tests
// share one definition of "two O-negatives available".
//
// The server has the same summary as a view. This is not a substitute for it:
// the portal already streams the units, and counting them here avoids a second
// round trip for a number that must agree with the list underneath it.

/// The portal's filter chips.
enum BloodStockFilter {
  available('Available'),
  quarantine('In quarantine'),
  expiringSoon('Expiring soon'),
  held('Held'),
  discarded('Discarded'),
  all('All');

  final String label;

  const BloodStockFilter(this.label);

  static BloodStockFilter fromName(String? value) {
    for (final f in BloodStockFilter.values) {
      if (f.name == value) return f;
    }
    return BloodStockFilter.available;
  }
}

/// How long before its use-by a unit counts as expiring soon. Short, because
/// a field hospital's fridge is small and the answer that matters is "use this
/// one next", not "order more in a month".
const Duration bloodExpiringSoon = Duration(days: 7);

/// One line of the shelf: a component in a group, and how many there are.
class BloodShelfRow {
  final BloodComponent component;
  final AboGroup abo;
  final RhD rh;
  final int available;
  final int inQuarantine;
  final int held;

  /// The soonest use-by among the available units, which is the one to reach
  /// for next; null when there are none.
  final DateTime? nextExpiry;

  const BloodShelfRow({
    required this.component,
    required this.abo,
    required this.rh,
    this.available = 0,
    this.inQuarantine = 0,
    this.held = 0,
    this.nextExpiry,
  });

  String get groupLabel => '${abo.label}${rh.sign}';

  /// Nothing on the shelf, though there may be units coming out of quarantine.
  bool get isEmpty => available == 0;
}

class BloodStock {
  BloodStock._();

  /// Whether [unit] is within [within] of its use-by at [now], and still
  /// usable. A discarded unit is not expiring; it has expired.
  static bool isExpiringSoon(
    BloodUnit unit,
    DateTime now, {
    Duration within = bloodExpiringSoon,
  }) =>
      !unit.status.isTerminal &&
      !unit.expiredAt(now) &&
      unit.useBy.isBefore(now.add(within));

  /// The shelf, one row per component and group, in the order the formulary
  /// lists components and then by group. Rows with nothing at all are left
  /// out: an empty fridge shows an empty shelf, not forty zeroes.
  static List<BloodShelfRow> shelves(
    Iterable<BloodUnit> units, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final byKey = <String, List<BloodUnit>>{};
    for (final u in units) {
      if (u.status.isTerminal) continue;
      byKey.putIfAbsent('${u.component.name}|${u.abo.name}|${u.rh.name}', () => [])
          .add(u);
    }

    final rows = <BloodShelfRow>[];
    for (final component in BloodComponent.values) {
      for (final abo in AboGroup.values) {
        for (final rh in RhD.values) {
          final group = byKey['${component.name}|${abo.name}|${rh.name}'];
          if (group == null || group.isEmpty) continue;
          final availableUnits = [
            for (final u in group)
              if (u.status == BloodUnitStatus.available && !u.expiredAt(at)) u,
          ];
          rows.add(BloodShelfRow(
            component: component,
            abo: abo,
            rh: rh,
            available: availableUnits.length,
            inQuarantine: group
                .where((u) => u.status == BloodUnitStatus.quarantine)
                .length,
            held: group.where((u) => u.status.isHeld).length,
            nextExpiry: availableUnits.isEmpty
                ? null
                : availableUnits
                    .map((u) => u.useBy)
                    .reduce((a, b) => a.isBefore(b) ? a : b),
          ));
        }
      }
    }
    return rows;
  }

  static bool matches(BloodUnit unit, BloodStockFilter filter, DateTime now) {
    switch (filter) {
      case BloodStockFilter.all:
        return true;
      case BloodStockFilter.available:
        return unit.status == BloodUnitStatus.available && !unit.expiredAt(now);
      case BloodStockFilter.quarantine:
        return unit.status == BloodUnitStatus.quarantine;
      case BloodStockFilter.expiringSoon:
        return isExpiringSoon(unit, now);
      case BloodStockFilter.held:
        return unit.status.isHeld;
      case BloodStockFilter.discarded:
        return unit.status == BloodUnitStatus.discarded;
    }
  }

  /// [units] narrowed by [filter] and by [query] against the donation number,
  /// the component and the group, soonest use-by first.
  static List<BloodUnit> apply(
    Iterable<BloodUnit> units, {
    BloodStockFilter filter = BloodStockFilter.available,
    String query = '',
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final q = query.trim().toLowerCase();
    final result = [
      for (final u in units)
        if (matches(u, filter, at) &&
            (q.isEmpty ||
                [
                  u.donationNumber,
                  u.component.displayName,
                  u.groupLabel,
                  // So "O neg" and "O-" both find an O-negative unit.
                  '${u.abo.label} ${u.rh.name}',
                ].any((s) => s.toLowerCase().contains(q))))
          u,
    ];
    result.sort((a, b) {
      final byUseBy = a.useBy.compareTo(b.useBy);
      return byUseBy != 0
          ? byUseBy
          : a.donationNumber.compareTo(b.donationNumber);
    });
    return result;
  }

  /// How many of [units] each filter chip would show.
  static Map<BloodStockFilter, int> counts(
    Iterable<BloodUnit> units, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    return {
      for (final f in BloodStockFilter.values)
        f: units.where((u) => matches(u, f, at)).length,
    };
  }
}
