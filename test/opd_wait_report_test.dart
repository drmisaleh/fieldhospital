// How long outpatients waited - arrival to ready, to the doctor, with the
// doctor, to sign-off - from the times every visit already records.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/opd_wait_report.dart';

final _at = DateTime(2026, 10, 6, 8);

ClinicalService _visit(
  String id, {
  int arrivedAt = 0,
  int? readyAt,
  int? calledAt,
  int? signedOffAt,
  bool booked = false,
  bool noShow = false,
  DateTime? noShowAt,
  String? cancelled,
  ServiceType type = ServiceType.opd,
}) {
  DateTime m(int minutes) => _at.add(Duration(minutes: minutes));
  return ClinicalService(
    id: id,
    patientId: 'p$id',
    type: type,
    timestamp: m(arrivedAt),
    isAdmissionScheduled: booked,
    isNoShow: noShow,
    noShowAt: noShowAt,
    readyAt: readyAt == null ? null : m(readyAt),
    consultStartedAt: calledAt == null ? null : m(calledAt),
    dischargeDateTime: signedOffAt == null ? null : m(signedOffAt),
    cancelledAt: cancelled == null ? null : m(arrivedAt + 5),
    cancelReason: cancelled,
  );
}

void main() {
  test('a median and the time nine in ten were within, by nearest rank', () {
    final s = OpdWaitStat.of([for (var i = 1; i <= 10; i++) Duration(minutes: i * 10)]);
    expect(s.count, 10);
    expect(s.median, const Duration(minutes: 50));
    expect(s.p90, const Duration(minutes: 90));

    final one = OpdWaitStat.of([const Duration(minutes: 7)]);
    expect(one.median, const Duration(minutes: 7));
    expect(one.p90, const Duration(minutes: 7));

    expect(OpdWaitStat.of(const []).median, isNull);
    // A negative interval is a clock set wrong, not a wait.
    expect(OpdWaitStat.of([const Duration(minutes: -3)]).count, 0);
  });

  test('the visits of a day, each interval from its own stamps', () {
    final r = OpdWaitReport.of([
      _visit('a', arrivedAt: 0, readyAt: 10, calledAt: 20, signedOffAt: 35),
      _visit('b', arrivedAt: 5, calledAt: 65, signedOffAt: 80),
      _visit('c', arrivedAt: 10, calledAt: 40),
      _visit('d', arrivedAt: 15, cancelled: 'Left without being seen'),
      _visit('e', booked: true, noShow: true),
      _visit('f', booked: true),
      _visit('g', arrivedAt: 20, calledAt: 25, cancelled: 'Opened in error'),
      _visit('h', type: ServiceType.er, calledAt: 1, signedOffAt: 2),
    ]);
    expect(r.arrived, 4, reason: 'a, b, c, d: the error, the bookings and the ER visit are not');
    expect(r.seen, 3);
    expect(r.signedOff, 2);
    expect(r.leftUnseen, 1);
    expect(r.missed, 1);
    expect(r.toReady.count, 1);
    // A no-show closed since (cancelled, is_no_show cleared) was still
    // missed: the count used to drop as the desk worked the Missed list.
    final closed = OpdWaitReport.of([
      _visit('e', booked: true, noShowAt: _at, cancelled: 'Could not reach the patient'),
    ]);
    expect(closed.missed, 1);
    expect(r.toReady.median, const Duration(minutes: 10));
    // 20, 60 and 30 minutes to the doctor.
    expect(r.toDoctor.count, 3);
    expect(r.toDoctor.median, const Duration(minutes: 30));
    expect(r.toDoctor.p90, const Duration(minutes: 60));
    // 15 and 15 with the doctor; 35 and 75 in all.
    expect(r.withDoctor.median, const Duration(minutes: 15));
    expect(r.total.median, const Duration(minutes: 35));
    expect(r.total.p90, const Duration(minutes: 75));
  });
}
