import 'clinical_action_models.dart';
import 'clinical_action_step.dart';
import 'standing_order_schedule.dart';

/// Where a follow-up stands against its target date ("Repeat CT in 48 h").
///
/// Upcoming until the day before, due on that last day, overdue once the date
/// has passed - when sweep_follow_ups (20261109100000) tells whoever ordered
/// it, and a day later the encounter's attending. A follow-up with no date
/// has no due state: it waits, open, until someone closes it.
class FollowUpDue {
  final DateTime dueAt;

  const FollowUpDue(this.dueAt);

  /// How long before its date a follow-up counts as due.
  static const dueWindow = Duration(hours: 24);

  /// The due time of [action] when it is an open follow-up with a date.
  static FollowUpDue? of(ClinicalAction action) {
    if (action is! FollowUpActionOrder) return null;
    final at = action.targetDate;
    if (at == null || actionStanding(action).isClosed) return null;
    return FollowUpDue(at);
  }

  DueState stateAt(DateTime now) => now.isAfter(dueAt)
      ? DueState.overdue
      : now.isAfter(dueAt.subtract(dueWindow))
          ? DueState.due
          : DueState.upcoming;
}

/// Open follow-ups the way a clinician reads them: by date, so the overdue
/// come first; those with no date last; ties by when they were ordered.
int compareFollowUps(FollowUpActionOrder a, FollowUpActionOrder b) {
  final da = a.targetDate, db = b.targetDate;
  if (da == null && db == null) return a.createdAt.compareTo(b.createdAt);
  if (da == null) return 1;
  if (db == null) return -1;
  final byDate = da.compareTo(db);
  return byDate != 0 ? byDate : a.createdAt.compareTo(b.createdAt);
}
