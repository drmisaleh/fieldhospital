import 'clinical_action_models.dart';

/// What the radiology portal shows. The portal was one list of every
/// imaging order, ultrasound and CT included, all of it the radiographers'
/// to schedule and report; each study now goes where its catalog entry
/// says it is done (20261224300000).
enum RadiologyView {
  /// The radiographer's studies done in the department, as patients arrive.
  department('department', 'Department'),

  /// The radiographer's studies done at the bedside: to book, then by the
  /// time they are booked for.
  portable('portable', 'Portable round'),

  /// The doctors' ultrasound, waiting for a doctor who performs it.
  ultrasound('ultrasound', 'Ultrasound'),

  /// Studies done at another hospital: not yet sent, then sent and awaiting
  /// their outside report.
  referrals('referrals', 'Referred out'),

  /// Every study completed on a day, and any cancelled from the chart that
  /// day, marked so: the day's record of the department.
  completed('completed', 'Completed'),

  /// The imaging study catalog.
  catalog('catalog', 'Catalog');

  final String slug;
  final String label;

  const RadiologyView(this.slug, this.label);

  static RadiologyView fromSlug(String? slug) =>
      values.firstWhere((v) => v.slug == slug, orElse: () => RadiologyView.department);
}

/// The radiology portal's lists, worked out from the orders as they stand.
class RadiologyWorklist {
  RadiologyWorklist._();

  /// Whether [o] is still to be done: not completed, not withdrawn, and not
  /// held by the ward.
  static bool isOpen(RadiologyActionOrder o) => !o.isCompleted && !o.isWithdrawn && !o.isHeld;

  /// The view an open order belongs to.
  static RadiologyView viewOf(RadiologyActionOrder o) {
    if (o.isReferral) return RadiologyView.referrals;
    if (o.isDoctorPerformed) return RadiologyView.ultrasound;
    return o.portable ? RadiologyView.portable : RadiologyView.department;
  }

  /// The orders [view] lists, in its order: the most urgent first, then the
  /// longest waiting; a portable round by booked time, the ones not yet
  /// booked first; a referral not yet sent before one awaiting its report;
  /// completed ones on [day], the latest first.
  static List<RadiologyActionOrder> of(
    Iterable<RadiologyActionOrder> orders,
    RadiologyView view, {
    DateTime? day,
  }) {
    if (view == RadiologyView.catalog) return const [];
    if (view == RadiologyView.completed) {
      final d = day ?? DateTime.now();
      bool sameDay(DateTime? t) => t != null && t.year == d.year && t.month == d.month && t.day == d.day;
      return orders
          .where((o) => (o.isCompleted || o.isWithdrawn) && sameDay(o.completedAt ?? o.updatedAt))
          .toList()
        ..sort((a, b) => (b.completedAt ?? b.updatedAt).compareTo(a.completedAt ?? a.updatedAt));
    }
    final open = orders.where((o) => isOpen(o) && viewOf(o) == view).toList();
    int urgencyThenAge(RadiologyActionOrder a, RadiologyActionOrder b) {
      final p = b.priority.index.compareTo(a.priority.index);
      return p != 0 ? p : a.createdAt.compareTo(b.createdAt);
    }

    switch (view) {
      case RadiologyView.portable:
        open.sort((a, b) {
          final at = a.isBooked ? a.scheduledAt : null;
          final bt = b.isBooked ? b.scheduledAt : null;
          if ((at == null) != (bt == null)) return at == null ? -1 : 1;
          if (at != null && bt != null) return at.compareTo(bt);
          return urgencyThenAge(a, b);
        });
      case RadiologyView.referrals:
        open.sort((a, b) {
          if (a.isReferredOut != b.isReferredOut) return a.isReferredOut ? 1 : -1;
          return urgencyThenAge(a, b);
        });
      default:
        open.sort(urgencyThenAge);
    }
    return open;
  }

  /// How many open orders each worklist view holds.
  static Map<RadiologyView, int> counts(Iterable<RadiologyActionOrder> orders) {
    final counts = <RadiologyView, int>{};
    for (final o in orders) {
      if (!isOpen(o)) continue;
      counts.update(viewOf(o), (n) => n + 1, ifAbsent: () => 1);
    }
    return counts;
  }
}
