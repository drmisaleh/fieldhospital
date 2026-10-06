// An outpatient visit's state: booked, waiting, in consultation, done,
// no-show, cancelled.
//
// The OPD portal used to know only "active" (no discharge) and "completed":
// a visit booked for next month was an active consultation, a patient who
// never came stayed open for ever, and nobody could see who was waiting.
// The state is read off the row exactly as opd_visit_state reads it in the
// database, and the mock mirrors set_opd_visit_state (20261118100000).

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_visit_actions.dart';

final _at = DateTime(2026, 10, 6, 9);

ClinicalService _visit(
  String id, {
  DateTime? at,
  bool booked = false,
  bool noShow = false,
  DateTime? called,
  DateTime? cancelled,
  DateTime? discharged,
  ServiceType type = ServiceType.opd,
}) =>
    ClinicalService(
      id: id,
      patientId: 'p1',
      type: type,
      timestamp: at ?? _at,
      isAdmissionScheduled: booked,
      isNoShow: noShow,
      consultStartedAt: called,
      cancelledAt: cancelled,
      cancelReason: cancelled == null ? null : 'Patient cancelled',
      dischargeDateTime: discharged,
    );

void main() {
  group('the state, read off the row', () {
    test('as opd_visit_state reads it', () {
      expect(_visit('a', booked: true).opdState, OpdVisitState.booked);
      expect(_visit('a').opdState, OpdVisitState.waiting);
      expect(_visit('a', called: _at).opdState, OpdVisitState.inConsultation);
      expect(_visit('a', called: _at, discharged: _at).opdState, OpdVisitState.done);
      expect(_visit('a', booked: true, noShow: true).opdState, OpdVisitState.noShow);
      expect(_visit('a', booked: true, cancelled: _at).opdState, OpdVisitState.cancelled);
    });

    test('a missed or cancelled visit is not open, although neither has a discharge', () {
      expect(_visit('a', booked: true).isOpen, isTrue);
      expect(_visit('a', booked: true, noShow: true).isOpen, isFalse);
      expect(_visit('a', cancelled: _at).isOpen, isFalse);
    });

    test('the clinic works its list from who is in, to who waited longest, to who is booked', () {
      final list = [
        _visit('done', discharged: _at.add(const Duration(hours: 2))),
        _visit('booked', booked: true, at: _at.add(const Duration(hours: 3))),
        _visit('waited-less', at: _at.add(const Duration(minutes: 30))),
        _visit('waited-longest', at: _at),
        _visit('in', called: _at),
        _visit('missed', booked: true, noShow: true),
      ]..sort(compareOpdQueue);
      expect(list.map((v) => v.id), [
        'in',
        'waited-longest',
        'waited-less',
        'booked',
        'done',
        'missed',
      ]);
    });

    test('a wait reads in minutes, then hours', () {
      expect(opdWaitLabel(_at, now: _at.add(const Duration(minutes: 8))), '8 min');
      expect(
        opdWaitLabel(_at, now: _at.add(const Duration(hours: 1, minutes: 25))),
        '1 h 25 min',
      );
    });
  });

  group('moving a visit', () {
    late MockDatabaseService db;

    Future<ClinicalService> add(ClinicalService v) async {
      final id = await db.addEncounter(v);
      return (await db.getEncountersStream('p1').first).firstWhere((e) => e.id == id);
    }

    Future<ClinicalService> reload(String id) async =>
        (await db.getEncountersStream('p1').first).firstWhere((e) => e.id == id);

    setUp(() => db = MockDatabaseService());

    test('checking a booking in files it at the arrival and keeps what it was booked for', () async {
      final bookedFor = DateTime.now().add(const Duration(days: 1));
      final v = await add(_visit('', booked: true, at: bookedFor));
      expect(await db.setOpdVisitState(v.id, OpdVisitState.waiting), OpdVisitState.waiting);
      final now = await reload(v.id);
      expect(now.isAdmissionScheduled, isFalse);
      expect(now.timestamp.isBefore(bookedFor), isTrue);
      expect(now.bookedFor, bookedFor);
    });

    test('calling in, and sending back to the queue', () async {
      final v = await add(_visit(''));
      expect(await db.setOpdVisitState(v.id, OpdVisitState.inConsultation),
          OpdVisitState.inConsultation);
      expect((await reload(v.id)).consultStartedAt, isNotNull);
      expect(await db.setOpdVisitState(v.id, OpdVisitState.waiting), OpdVisitState.waiting);
      expect((await reload(v.id)).consultStartedAt, isNull);
    });

    test('only a booking is a no-show, and a late arrival is still seen', () async {
      final waiting = await add(_visit(''));
      expect(
        () => db.setOpdVisitState(waiting.id, OpdVisitState.noShow),
        throwsA(isA<StateError>()),
      );
      final booked = await add(_visit('', booked: true));
      expect(await db.setOpdVisitState(booked.id, OpdVisitState.noShow), OpdVisitState.noShow);
      expect(await db.setOpdVisitState(booked.id, OpdVisitState.inConsultation),
          OpdVisitState.inConsultation);
    });

    test('a cancellation needs a reason, and can be undone', () async {
      final v = await add(_visit('', booked: true));
      expect(
        () => db.setOpdVisitState(v.id, OpdVisitState.cancelled),
        throwsA(isA<StateError>()),
      );
      expect(
        await db.setOpdVisitState(v.id, OpdVisitState.cancelled, reason: 'Booked in error'),
        OpdVisitState.cancelled,
      );
      expect((await reload(v.id)).cancelReason, 'Booked in error');
      expect(await db.restoreOpdVisit(v.id), OpdVisitState.booked);
    });

    test('a signed-off visit and a non-OPD encounter are not moved', () async {
      final done = await add(_visit('', discharged: _at));
      expect(
        () => db.setOpdVisitState(done.id, OpdVisitState.waiting),
        throwsA(isA<StateError>()),
      );
      final er = await add(_visit('', type: ServiceType.er));
      expect(
        () => db.setOpdVisitState(er.id, OpdVisitState.waiting),
        throwsA(isA<StateError>()),
      );
    });
  });
}
