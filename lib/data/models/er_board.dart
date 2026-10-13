import 'casualty_board.dart';
import 'clinical_service.dart';
import 'lab_draw_schedule.dart' show onHospitalClock;
import 'patient.dart';

// The ER board as pure rules over the visits the app holds - which visits
// it shows, in what order, and what it counts - so the portal only draws it
// and the rules are tested directly.
//
// The board used to show the visits that arrived on the selected calendar
// day of the device: a patient who came in at 23:00 and was still being
// treated left the board at midnight. Its default is now everyone in the ER
// - every open ER visit, whatever day it began - with a day's arrivals a
// view of its own; and "today" is the hospital's day, not the device's.

/// Which ER visits the board shows.
enum ErBoardView {
  /// Every open ER visit, whatever day it began.
  now('In the ER now'),

  /// The visits that arrived on one day of the hospital's calendar, open or
  /// not.
  day('By day');

  const ErBoardView(this.label);
  final String label;
}

/// What the board is narrowed to. All of it but the search is kept in the
/// URL; the search is usually a patient's name.
class ErBoardQuery {
  final ErBoardView view;

  /// A day of the hospital's calendar, for [ErBoardView.day]; null is today.
  final DateTime? day;
  final ErTriageLevel? triage;

  /// A room id, or 'none' for visits in no room; null is every room.
  final String? room;

  /// A service line id, or 'general' for visits on none; null is every line.
  final String? line;
  final String search;

  /// Only the visits whose attending is the signed-in user.
  final bool mine;

  /// Only the open visits no clinician has marked seen.
  final bool notSeen;

  const ErBoardQuery({
    this.view = ErBoardView.now,
    this.day,
    this.triage,
    this.room,
    this.line,
    this.search = '',
    this.mine = false,
    this.notSeen = false,
  });

  bool get isNarrowed =>
      triage != null ||
      room != null ||
      line != null ||
      mine ||
      notSeen ||
      search.trim().isNotEmpty;

  ErBoardQuery copyWith({
    ErBoardView? view,
    DateTime? day,
    ErTriageLevel? triage,
    bool clearTriage = false,
    String? room,
    bool clearRoom = false,
    String? line,
    bool clearLine = false,
    String? search,
    bool? mine,
    bool? notSeen,
  }) =>
      ErBoardQuery(
        view: view ?? this.view,
        day: day ?? this.day,
        triage: clearTriage ? null : (triage ?? this.triage),
        room: clearRoom ? null : (room ?? this.room),
        line: clearLine ? null : (line ?? this.line),
        search: search ?? this.search,
        mine: mine ?? this.mine,
        notSeen: notSeen ?? this.notSeen,
      );

  /// The view and day only: every filter let go.
  ErBoardQuery get cleared => ErBoardQuery(view: view, day: day);

  Map<String, String> toParams() => {
        if (view == ErBoardView.day) 'view': 'day',
        if (view == ErBoardView.day && day != null) 'date': _date(day!),
        if (triage != null) 'triage': triage!.name,
        'room': ?room,
        'line': ?line,
        if (mine) 'mine': '1',
        if (notSeen) 'unseen': '1',
      };

  /// From the URL. A link carrying only a date (the board's old links)
  /// opens that day.
  factory ErBoardQuery.fromParams(Map<String, String> params, {String search = ''}) {
    final day = DateTime.tryParse(params['date'] ?? '');
    final byDay = params['view'] == 'day' || (params['view'] == null && day != null);
    return ErBoardQuery(
      view: byDay ? ErBoardView.day : ErBoardView.now,
      day: day == null ? null : DateTime(day.year, day.month, day.day),
      triage: ErTriageLevel.values.where((t) => t.name == params['triage']).firstOrNull,
      room: params['room'],
      line: params['line'],
      search: search,
      mine: params['mine'] == '1',
      notSeen: params['unseen'] == '1',
    );
  }

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// How long a stay has gone on, as the ER reads it: under two hours, two
/// to four, or past the four-hour standard. The card's clock and the
/// canvas's pill both use it.
enum ErStayBand { short, long, overLimit }

/// What the board counts for the visits in view.
class ErBoardSummary {
  final int total;
  final int untriaged;

  /// In the ER longer than [ErBoard.longStay].
  final int longStays;
  final int stillIn;
  final int left;

  /// Open visits no clinician has marked seen yet.
  final int notSeen;

  /// Open visits in the ER longer than [ErBoard.staleStay]: most likely
  /// patients who left or were moved without their visit being closed.
  final int overADay;

  /// The middle wait from arrival to a clinician, of the visits seen; null
  /// when none was.
  final Duration? medianToDoctor;

  /// The middle length of stay of the visits that have left; null when none
  /// has.
  final Duration? medianStay;

  const ErBoardSummary({
    required this.total,
    required this.untriaged,
    required this.longStays,
    required this.stillIn,
    required this.left,
    this.notSeen = 0,
    this.overADay = 0,
    this.medianToDoctor,
    this.medianStay,
  });
}

class ErBoard {
  ErBoard._();

  /// A stay the board marks as long: the four-hour ER standard.
  static const longStay = Duration(hours: 4);

  /// A stay so long the visit was probably never closed: a day.
  static const staleStay = Duration(hours: 24);

  /// The hospital's date [now] falls on ([offset]: the hospital's UTC
  /// offset, or null for the device's own clock).
  static DateTime today(DateTime now, Duration? offset) {
    final t = onHospitalClock(now, offset);
    return DateTime(t.year, t.month, t.day);
  }

  /// The hospital's date [encounter] arrived on.
  static DateTime arrivalDay(ClinicalService encounter, Duration? offset) =>
      today(encounter.timestamp, offset);

  /// How long [encounter] has been, or was, in the ER: to its discharge or
  /// cancellation, else to [now].
  static Duration stay(ClinicalService encounter, DateTime now) {
    final end = encounter.dischargeDateTime ?? encounter.cancelledAt ?? now;
    final d = end.difference(encounter.timestamp);
    return d.isNegative ? Duration.zero : d;
  }

  static ErStayBand stayBand(Duration stay) => stay >= longStay
      ? ErStayBand.overLimit
      : (stay >= const Duration(hours: 2) ? ErStayBand.long : ErStayBand.short);

  /// "45 min", "2 h 05 min".
  static String formatStay(Duration stay) {
    if (stay.inMinutes < 60) return '${stay.inMinutes} min';
    return '${stay.inHours} h ${(stay.inMinutes % 60).toString().padLeft(2, '0')} min';
  }

  /// The ER visits [view] covers, before any filter.
  static List<ClinicalService> inView(
    Iterable<ClinicalService> encounters, {
    required ErBoardView view,
    DateTime? day,
    required DateTime now,
    Duration? offset,
  }) {
    final er = encounters.where((e) => e.type == ServiceType.er);
    switch (view) {
      case ErBoardView.now:
        return er.where((e) => e.isOpen).toList();
      case ErBoardView.day:
        final d = day ?? today(now, offset);
        return er.where((e) => arrivalDay(e, offset) == d).toList();
    }
  }

  /// The board's rows for [query]: the visits in its view, narrowed by its
  /// filters. Everyone in the ER is in order of acuity - untriaged first,
  /// then Red, Blue, Yellow, Green, Black - and the longest waiting first
  /// within it; a day's arrivals are newest first.
  static List<CasualtyRow> rows(
    Iterable<ClinicalService> encounters, {
    required Map<String, Patient> patientsById,
    required ErBoardQuery query,
    required DateTime now,
    Duration? offset,
    String? me,
  }) {
    final q = query.search.trim().toLowerCase();
    final rows = <CasualtyRow>[
      for (final e in inView(encounters, view: query.view, day: query.day, now: now, offset: offset))
        if (_passes(e, query, patientsById[e.patientId], q, me))
          CasualtyRow(encounter: e, patient: patientsById[e.patientId], waiting: stay(e, now)),
    ];
    if (query.view == ErBoardView.now) {
      rows.sort(CasualtyBoard.compare);
    } else {
      rows.sort((a, b) {
        final t = b.encounter.timestamp.compareTo(a.encounter.timestamp);
        return t != 0 ? t : a.encounter.id.compareTo(b.encounter.id);
      });
    }
    return rows;
  }

  static bool _passes(ClinicalService e, ErBoardQuery query, Patient? patient, String q, String? me) {
    if (query.mine && (me == null || e.attendingId != me)) return false;
    if (query.notSeen && (!e.isOpen || e.seenAt != null)) return false;
    if (query.triage != null && e.triageLevel != query.triage) return false;
    if (query.room != null && (e.erRoomId ?? 'none') != query.room) return false;
    if (query.line != null && (e.serviceLineId ?? 'general') != query.line) return false;
    if (q.isEmpty) return true;
    return [
      patient?.name,
      e.visitId,
      e.casualtyTag,
      e.chiefComplaint,
    ].any((s) => s != null && s.toLowerCase().contains(q));
  }

  static ErBoardSummary summary(Iterable<CasualtyRow> rows) {
    var untriaged = 0, longStays = 0, stillIn = 0, left = 0, notSeen = 0, overADay = 0;
    final toDoctor = <Duration>[];
    final stays = <Duration>[];
    for (final r in rows) {
      final e = r.encounter;
      final seen = doorToDoctor(e);
      if (seen != null) toDoctor.add(seen);
      if (e.isOpen) {
        stillIn++;
        if (e.triageLevel == null) untriaged++;
        if (e.seenAt == null) notSeen++;
        if (r.waiting >= longStay) longStays++;
        if (r.waiting >= staleStay) overADay++;
      } else {
        left++;
        if (e.dischargeDateTime != null) stays.add(r.waiting);
      }
    }
    return ErBoardSummary(
      total: rows.length,
      untriaged: untriaged,
      longStays: longStays,
      stillIn: stillIn,
      left: left,
      notSeen: notSeen,
      overADay: overADay,
      medianToDoctor: _median(toDoctor),
      medianStay: _median(stays),
    );
  }

  /// From arrival to the first clinician, once one has seen the patient.
  static Duration? doorToDoctor(ClinicalService e) {
    final seen = e.seenAt;
    if (seen == null) return null;
    final d = seen.difference(e.timestamp);
    return d.isNegative ? Duration.zero : d;
  }

  static Duration? _median(List<Duration> values) {
    if (values.isEmpty) return null;
    final sorted = [...values]..sort();
    final mid = sorted.length ~/ 2;
    return sorted.length.isOdd ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) ~/ 2;
  }

  /// How many visits each view holds, before the filters: for the view
  /// switch.
  static Map<ErBoardView, int> viewCounts(
    Iterable<ClinicalService> encounters, {
    DateTime? day,
    required DateTime now,
    Duration? offset,
  }) =>
      {
        for (final v in ErBoardView.values)
          v: inView(encounters, view: v, day: day, now: now, offset: offset).length,
      };
}
