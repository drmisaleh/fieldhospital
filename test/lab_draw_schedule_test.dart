import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_draw_schedule.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/data/models/order_duplicates.dart';
import 'package:icrc_fieldhospital/data/models/order_signals.dart';
import 'package:icrc_fieldhospital/data/models/standing_order_schedule.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

/// A lab order may be timed - the 06:00 bloods ordered on the evening round -
/// and may repeat as a series of timed orders (20261110100000).
final _now = DateTime(2026, 10, 2, 22);

LabActionOrder _lab(
  String id, {
  DateTime? drawAt,
  String status = 'requested',
  List<String> tests = const ['FBC'],
  String encounterId = 'e1',
  String? seriesId,
  int? seriesIndex,
  int? seriesCount,
}) =>
    LabActionOrder(
      id: id,
      patientId: 'p-$encounterId',
      encounterId: encounterId,
      planId: 'plan1',
      createdAt: _now.subtract(const Duration(hours: 1)),
      updatedAt: _now.subtract(const Duration(hours: 1)),
      status: status,
      tests: tests,
      drawAt: drawAt,
      seriesId: seriesId,
      seriesIndex: seriesIndex,
      seriesCount: seriesCount,
      seriesEveryHours: seriesId == null ? null : 24,
    );

void main() {
  test("a device's offset names the hospital's time zone", () {
    expect(facilityZoneForOffset(const Duration(hours: 3)), 'Etc/GMT-3');
    expect(facilityZoneForOffset(const Duration(hours: -5)), 'Etc/GMT+5');
    expect(facilityZoneForOffset(Duration.zero), 'UTC');
    expect(facilityZoneForOffset(const Duration(hours: 5, minutes: 30)), 'UTC', reason: 'no Etc name for half hours');
  });

  group('round times', () {
    test('read from the setting, with the defaults when it is missing', () {
      expect(LabRoundTimes.fromMap({'morning_round': '07:00:00', 'evening_round': '19:30'}).evening, '19:30');
      expect(LabRoundTimes.fromMap(null).morning, '06:00');
      expect(LabRoundTimes.fromMap({'morning_round': 'garbage'}).morning, '06:00');
    });

    test('the next round is today when it is still ahead, else tomorrow', () {
      const rounds = LabRoundTimes.defaults;
      expect(rounds.nextMorning(_now), DateTime(2026, 10, 3, 6));
      expect(rounds.nextEvening(DateTime(2026, 10, 2, 9)), DateTime(2026, 10, 2, 18));
      expect(rounds.nextEvening(DateTime(2026, 10, 2, 18)), DateTime(2026, 10, 3, 18));
    });
  });

  group('a timed draw', () {
    final tomorrow = DateTime(2026, 10, 3, 6);

    test('is scheduled, then due half an hour before, then overdue an hour after', () {
      final due = LabDrawDue.of(_lab('a', drawAt: tomorrow))!;
      expect(due.stateAt(_now), DueState.upcoming);
      expect(due.stateAt(DateTime(2026, 10, 3, 5, 29)), DueState.upcoming);
      expect(due.stateAt(DateTime(2026, 10, 3, 5, 30)), DueState.due);
      expect(due.stateAt(DateTime(2026, 10, 3, 6, 59)), DueState.due);
      expect(due.stateAt(DateTime(2026, 10, 3, 7)), DueState.overdue);
    });

    test('has no due time once drawn, or held, or with no time', () {
      expect(LabDrawDue.of(_lab('a', drawAt: tomorrow, status: 'collected')), isNull);
      expect(LabDrawDue.of(_lab('b', drawAt: tomorrow, status: 'held')), isNull);
      expect(LabDrawDue.of(_lab('c')), isNull);
    });

    test('scheduled is not pending, not new to nursing, and says so', () {
      final scheduled = _lab('a', drawAt: _now.add(const Duration(hours: 8)));
      expect(actionStanding(scheduled, now: _now), ActionStanding.scheduled);
      expect(actionStanding(scheduled, now: DateTime(2026, 10, 3, 5, 45)), ActionStanding.pending);
      final real = _lab('b', drawAt: DateTime.now().add(const Duration(hours: 8)));
      expect(awaitsAcknowledgement(real), isFalse);
      expect(statusLabel(real), 'Scheduled');
    });

    test('the schedule reads it as due and late, and the ward counts the due', () {
      final late = _lab('late', drawAt: _now.subtract(const Duration(hours: 2)));
      final due = _lab('due', drawAt: _now.add(const Duration(minutes: 10)), encounterId: 'e2');
      final later = _lab('later', drawAt: _now.add(const Duration(hours: 8)), encounterId: 'e3');
      final schedule = StandingSchedule.of(actions: [late, due, later], now: _now);
      expect(schedule.isOverdue(late), isTrue);
      expect(schedule.isDue(due), isTrue);
      expect(schedule.isDue(later), isFalse);
      final signals = orderSignalsByEncounter(actions: [late, due, later], now: _now);
      expect(signals['e1']!.drawsDue, 1);
      expect(signals['e1']!.overdue, 0, reason: 'a draw is counted as a draw, not twice');
      expect(signals['e2']!.drawsDue, 1);
      expect(signals.containsKey('e3'), isFalse);
    });

    test("is not on the laboratory's bench until due, and waits from its draw time", () {
      final encounter =
          ClinicalService(id: 'e1', patientId: 'p-e1', type: ServiceType.admission, timestamp: _now);
      final items = LabWorklist.build(
        requests: [
          _lab('later', drawAt: _now.add(const Duration(hours: 8))),
          _lab('due', drawAt: _now.subtract(const Duration(minutes: 20))),
          _lab('now'),
        ],
        encounters: [encounter],
        now: _now,
      );
      expect(items.map((i) => i.request.id).toSet(), {'due', 'now'});
      expect(items.firstWhere((i) => i.request.id == 'due').waited, const Duration(minutes: 20));
    });
  });

  group('a series', () {
    test('runs a week and fourteen draws at most', () {
      expect(LabRepeat.maxCountFor(24), 7);
      expect(LabRepeat.maxCountFor(12), 14);
      expect(LabRepeat.maxCountFor(6), 14);
      expect(const LabRepeat(everyHours: 24, count: 8).isValid, isFalse);
      expect(const LabRepeat(everyHours: 24, count: 3).isValid, isTrue);
    });

    test('is saved as one timed order per draw, numbered, sharing a series', () {
      final staged = LabActionOrder(
        id: '',
        patientId: 'p1',
        encounterId: 'e1',
        planId: '',
        createdAt: _now,
        updatedAt: _now,
        tests: const ['FBC'],
        drawAt: DateTime(2026, 10, 3, 6),
        seriesCount: 3,
        seriesEveryHours: 24,
      );
      final draws = expandLabSeries(staged, seriesId: 's1', now: _now);
      expect(draws.map((d) => d.drawAt), [
        DateTime(2026, 10, 3, 6),
        DateTime(2026, 10, 4, 6),
        DateTime(2026, 10, 5, 6),
      ]);
      expect(draws.map((d) => d.seriesIndex), [1, 2, 3]);
      expect(draws.every((d) => d.seriesId == 's1' && d.seriesCount == 3), isTrue);
      // Once is once.
      expect(expandLabSeries(_lab('x'), seriesId: 's2', now: _now), hasLength(1));
      // And the fields survive the database's round trip.
      final back = parseClinicalActionFromMap(draws[1].toMap()) as LabActionOrder;
      expect(back.drawAt, DateTime(2026, 10, 4, 6));
      expect((back.seriesId, back.seriesIndex, back.seriesCount, back.seriesEveryHours), ('s1', 2, 3, 24));
    });

    test('a series key is made without a 32-bit shift, which is 0 on the web', () {
      final ids = {for (var i = 0; i < 50; i++) newLabSeriesId()};
      expect(ids, hasLength(50));
      expect(ids.every((id) => RegExp(r'^series_[0-9a-f]{30}$').hasMatch(id)), isTrue);
    });

    test('the same test at another time is another draw in one form', () {
      final staged = <ClinicalAction>[_lab('', tests: ['FBC'])];
      expect(stageOrder(staged, _lab('', tests: ['FBC'], drawAt: DateTime(2026, 10, 3, 6))).add, isNotNull);
      expect(stageOrder(staged, _lab('', tests: ['FBC'])).add, isNull);
    });

    test('the ward list groups each round, patients together, overdue first', () {
      final rounds = drawRounds([
        _lab('a', drawAt: DateTime(2026, 10, 3, 6), encounterId: 'e1'),
        _lab('b', drawAt: DateTime(2026, 10, 3, 6), encounterId: 'e2', tests: ['U&E']),
        _lab('c', drawAt: DateTime(2026, 10, 2, 20), encounterId: 'e3'),
        _lab('d', drawAt: DateTime(2026, 10, 4, 6), encounterId: 'e1'),
        _lab('e'),
      ], now: _now);
      expect(rounds.map((r) => r.at), [DateTime(2026, 10, 2, 20), DateTime(2026, 10, 3, 6)],
          reason: 'not after the next 12 hours, nor untimed');
      expect(rounds.first.stateAt(_now), DueState.overdue);
      expect(rounds.last.draws.map((d) => d.id), ['a', 'b']);
    });
  });

  group('the mock does as the server does', () {
    test('stopping a series cancels the draws not yet taken', () async {
      final db = MockDatabaseService()
        ..addClinicalActionForTest(
            _lab('1', drawAt: _now, status: 'collected', seriesId: 's', seriesIndex: 1, seriesCount: 3))
        ..addClinicalActionForTest(
            _lab('2', drawAt: _now.add(const Duration(days: 1)), seriesId: 's', seriesIndex: 2, seriesCount: 3))
        ..addClinicalActionForTest(
            _lab('3', drawAt: _now.add(const Duration(days: 2)), seriesId: 's', seriesIndex: 3, seriesCount: 3));
      await expectLater(db.stopLabSeries('s', ' '), throwsA(isA<StateError>()));
      expect(await db.stopLabSeries('s', 'Hb stable'), 2);
      final actions = await db.getActionsForEncounterStream('e1').first;
      expect({for (final a in actions) a.id: a.status}, {'1': 'collected', '2': 'cancelled', '3': 'cancelled'});
    });

    test('a discharge cancels the draws timed for after it', () async {
      final db = MockDatabaseService()
        ..addClinicalActionForTest(_lab('future', drawAt: DateTime.now().add(const Duration(hours: 8))))
        ..addClinicalActionForTest(_lab('due', drawAt: DateTime.now().subtract(const Duration(minutes: 5))))
        ..addClinicalActionForTest(DispositionActionOrder(
          id: 'd1',
          patientId: 'p-e1',
          encounterId: 'e1',
          planId: 'plan1',
          createdAt: _now,
          updatedAt: _now,
          disposition: EncounterDisposition.dischargeHome,
        ));
      await db.executeEncounterDischarge(
        encounterId: 'e1',
        patientId: 'p-e1',
        dispositionOrderId: 'd1',
        disposition: EncounterDisposition.dischargeHome,
        executedById: 'u1',
      );
      final actions = await db.getActionsForEncounterStream('e1').first;
      expect(actions.firstWhere((a) => a.id == 'future').status, 'cancelled');
      expect(actions.firstWhere((a) => a.id == 'due').status, 'requested');
    });
  });

  group('the hospital\'s clock', () {
    test('a zone as hospital_settings keeps it is read back to its offset', () {
      expect(facilityOffsetForZone('UTC'), Duration.zero);
      expect(facilityOffsetForZone('Etc/GMT-3'), const Duration(hours: 3));
      expect(facilityOffsetForZone('Etc/GMT+5'), const Duration(hours: -5));
      expect(facilityOffsetForZone('Asia/Baghdad'), isNull);
      for (final h in [-5, 0, 3, 9]) {
        expect(facilityOffsetForZone(facilityZoneForOffset(Duration(hours: h))), Duration(hours: h));
      }
    });

    test('the hospital\'s day, not the server\'s or the device\'s', () {
      // 22:30 UTC on the 7th is 01:30 on the 8th at UTC+3.
      final at = DateTime.utc(2026, 10, 7, 22, 30);
      final now = DateTime.utc(2026, 10, 8, 6);
      expect(LabCompletedGroup.of(at, now, offset: const Duration(hours: 3)), LabCompletedGroup.today);
      expect(LabCompletedGroup.of(at, now, offset: Duration.zero), LabCompletedGroup.yesterday);
    });
  });
}
