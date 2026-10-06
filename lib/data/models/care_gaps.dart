import 'package:intl/intl.dart';

import 'antenatal_visit.dart';
import 'immunisation.dart';
import 'pregnancy.dart';

// Care gaps: what a patient is due for, and has not had, worked out from
// what the chart already holds. Epic's Health Maintenance does this from
// topics; here two that matter in a field clinic: a child's vaccinations
// against the EPI schedule, and a pregnancy's antenatal care against WHO's
// eight contacts. Pure, so the card and its tests share it.

enum CareGapLevel { due, overdue }

class CareGap {
  /// Stable per gap, for keys.
  final String id;
  final String title;

  /// "Due since 12 Sep (6 weeks)", "Not recorded this pregnancy".
  final String detail;
  final CareGapLevel level;

  /// The dose to record, when the gap is a vaccination.
  final EpiDose? dose;

  const CareGap({
    required this.id,
    required this.title,
    required this.detail,
    required this.level,
    this.dose,
  });
}

final _day = DateFormat('d MMM yyyy');

DateTime _date(DateTime d) => DateTime(d.year, d.month, d.day);

/// A dose is overdue four weeks after it fell due.
const _overdueAfter = Duration(days: 28);

/// The last age a vaccine is still given at as catch-up; older children are
/// not offered it.
const _catchUpUntilDays = {'BCG': 365, 'Rota': 730};

/// The doses of [schedule] - the clinic's, else [epiSchedule] - a child
/// born on [dob] is due for by [today] and has not had, oldest first. Only
/// under five.
List<CareGap> childImmunisationGaps(
  DateTime dob,
  Iterable<Immunisation> given,
  DateTime today, {
  List<EpiDose> schedule = epiSchedule,
}) {
  final day = _date(today);
  final born = _date(dob);
  final ageDays = day.difference(born).inDays;
  if (ageDays < 0 || ageDays >= 5 * 365) return const [];
  final had = {for (final i in given) '${i.vaccine}#${i.dose}'};
  return [
    for (final d in schedule)
      if (!had.contains('${d.vaccine}#${d.dose}') &&
          ageDays >= d.dueAtDays &&
          ageDays <= (_catchUpUntilDays[d.vaccine] ?? 5 * 365))
        CareGap(
          id: 'epi-${d.vaccine}-${d.dose}',
          title: d.label,
          detail: 'Due since ${_day.format(born.add(Duration(days: d.dueAtDays)))} (${d.dueAtLabel})',
          level: day.difference(born.add(Duration(days: d.dueAtDays))) > _overdueAfter
              ? CareGapLevel.overdue
              : CareGapLevel.due,
          dose: d,
        ),
  ];
}

/// WHO's eight antenatal contacts, by week of gestation.
const ancContactWeeks = [12, 20, 26, 30, 34, 36, 38, 40];

/// What [pregnancy] is due for by [today] from its antenatal [visits]: the
/// next contact, the tests and doses not yet recorded this pregnancy.
/// Nothing for a pregnancy that has ended or whose dates are unknown.
List<CareGap> antenatalGaps(
  Pregnancy pregnancy,
  Iterable<AntenatalVisit> visits,
  DateTime today,
) {
  if (!pregnancy.isActive) return const [];
  final gaDays = pregnancy.gestationDaysOn(today);
  if (gaDays == null || gaDays < 0) return const [];
  final weeks = gaDays ~/ 7;
  final mine = visits.where((v) => v.pregnancyId == pregnancy.id).toList()
    ..sort((a, b) => a.visitedAt.compareTo(b.visitedAt));
  final gaps = <CareGap>[];

  // The next contact.
  if (mine.isEmpty) {
    gaps.add(CareGap(
      id: 'anc-contact',
      title: 'First antenatal contact',
      detail: 'None recorded; ${pregnancy.gestationLabelOn(today)} pregnant',
      level: weeks > 16 ? CareGapLevel.overdue : CareGapLevel.due,
    ));
  } else {
    final last = mine.last;
    final booked = last.nextVisitOn;
    if (booked != null && _date(today).isAfter(_date(booked).add(const Duration(days: 3)))) {
      gaps.add(CareGap(
        id: 'anc-contact',
        title: 'Antenatal contact',
        detail: 'Was due ${_day.format(booked)}; last seen ${_day.format(last.visitedAt)}',
        level: CareGapLevel.overdue,
      ));
    } else if (booked == null) {
      final lastWeeks = (pregnancy.gestationDaysOn(last.visitedAt) ?? 0) ~/ 7;
      final next = ancContactWeeks.where((w) => w > lastWeeks).firstOrNull;
      if (next != null && weeks >= next) {
        gaps.add(CareGap(
          id: 'anc-contact',
          title: 'Antenatal contact ($next weeks)',
          detail: 'Last seen ${_day.format(last.visitedAt)}; ${pregnancy.gestationLabelOn(today)} now',
          level: weeks >= next + 2 ? CareGapLevel.overdue : CareGapLevel.due,
        ));
      }
    }
  }

  // Tests and doses each pregnancy should have.
  bool tested(TestResult? r) => r == TestResult.negative || r == TestResult.positive;
  void unless(bool done, String id, String title) {
    if (!done) {
      gaps.add(CareGap(id: id, title: title, detail: 'Not recorded this pregnancy', level: CareGapLevel.due));
    }
  }

  unless(mine.any((v) => tested(v.hivResult)), 'anc-hiv', 'HIV test');
  unless(mine.any((v) => tested(v.syphilisResult)), 'anc-syphilis', 'Syphilis test');
  unless(mine.any((v) => v.haemoglobin != null), 'anc-hb', 'Haemoglobin');
  unless(mine.any((v) => v.ttDose != null), 'anc-td', 'Td (tetanus-diphtheria) dose');

  // Intermittent preventive treatment of malaria, monthly from 13 weeks.
  if (weeks >= 13) {
    final lastIpt = mine.where((v) => v.iptDose != null).lastOrNull;
    if (lastIpt == null || _date(today).difference(_date(lastIpt.visitedAt)).inDays > 28) {
      gaps.add(CareGap(
        id: 'anc-iptp',
        title: 'IPTp-SP (where malaria is endemic)',
        detail: lastIpt == null
            ? 'None recorded; due monthly from 13 weeks'
            : 'Last dose ${_day.format(lastIpt.visitedAt)}; due monthly',
        level: CareGapLevel.due,
      ));
    }
  }
  return gaps;
}
