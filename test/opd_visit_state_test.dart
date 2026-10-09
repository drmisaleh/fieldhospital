// An outpatient visit's state: booked, waiting, ready, in consultation,
// done, no-show, cancelled.
//
// The OPD portal used to know only "active" (no discharge) and "completed":
// a visit booked for next month was an active consultation, a patient who
// never came stayed open for ever, and nobody could see who was waiting.
// The state is read off the row exactly as opd_visit_state reads it in the
// database, and the mock mirrors set_opd_visit_state (20261121100000).

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/order_repeat.dart' show heldUntil;
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/diagnosis_model.dart';
import 'package:icrc_fieldhospital/data/models/outpatient_clinic.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/opd_visit_actions.dart';

final _at = DateTime(2026, 10, 6, 9);

/// Somebody at the desk: the database's own rules run for a signed-in user.
class _SignedIn extends MockAuthService {
  @override
  UserProfile? get currentUser =>
      UserProfile(uid: 'u1', name: 'Desk', email: 'd@x.org', role: 'admin');
}

ClinicalService _visit(
  String id, {
  DateTime? at,
  bool booked = false,
  bool noShow = false,
  DateTime? called,
  DateTime? ready,
  DateTime? cancelled,
  DateTime? discharged,
  ServiceType type = ServiceType.opd,
  String patientId = 'p1',
  String? clinicId,
  String? attending,
  String? createdBy,
}) => ClinicalService(
  id: id,
  patientId: patientId,
  clinicId: clinicId,
  attendingId: attending,
  createdBy: createdBy,
  readyAt: ready,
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
      expect(_visit('a', ready: _at).opdState, OpdVisitState.ready);
      expect(
        _visit('a', ready: _at, called: _at).opdState,
        OpdVisitState.inConsultation,
      );
      expect(_visit('a', called: _at).opdState, OpdVisitState.inConsultation);
      expect(
        _visit('a', called: _at, discharged: _at).opdState,
        OpdVisitState.done,
      );
      expect(
        _visit('a', booked: true, noShow: true).opdState,
        OpdVisitState.noShow,
      );
      expect(
        _visit('a', booked: true, cancelled: _at).opdState,
        OpdVisitState.cancelled,
      );
    });

    test(
      'a missed or cancelled visit is not open, although neither has a discharge',
      () {
        expect(_visit('a', booked: true).isOpen, isTrue);
        expect(_visit('a', booked: true, noShow: true).isOpen, isFalse);
        expect(_visit('a', cancelled: _at).isOpen, isFalse);
      },
    );

    test(
      'the clinic works its list from who is in, to who waited longest, to who is booked',
      () {
        final list = [
          _visit('done', discharged: _at.add(const Duration(hours: 2))),
          _visit('booked', booked: true, at: _at.add(const Duration(hours: 3))),
          _visit('waited-less', at: _at.add(const Duration(minutes: 30))),
          _visit('waited-longest', at: _at),
          _visit('in', called: _at),
          _visit(
            'ready-later',
            at: _at,
            ready: _at.add(const Duration(minutes: 20)),
          ),
          _visit(
            'ready-first',
            at: _at.add(const Duration(minutes: 5)),
            ready: _at.add(const Duration(minutes: 10)),
          ),
          _visit('missed', booked: true, noShow: true),
        ]..sort(compareOpdQueue);
        expect(list.map((v) => v.id), [
          'in',
          'ready-first',
          'ready-later',
          'waited-longest',
          'waited-less',
          'booked',
          'done',
          'missed',
        ]);
      },
    );

    // In a clinic of three doctors Call Next handed one doctor the patient
    // booked with another.
    test('the next patient is the caller\'s own, then nobody\'s, then anyone\'s', () {
      final theirs = _visit('theirs', at: _at, attending: 'drB');
      final nobodys = _visit('nobodys', at: _at.add(const Duration(minutes: 5)));
      final mine = _visit('mine', at: _at.add(const Duration(minutes: 10)), attending: 'drA');
      expect(nextOpdPatient([theirs, nobodys, mine], me: 'drA')!.id, 'mine');
      expect(nextOpdPatient([theirs, nobodys], me: 'drA')!.id, 'nobodys');
      expect(nextOpdPatient([theirs], me: 'drA')!.id, 'theirs');
      // Without a caller, the queue as it stands.
      expect(nextOpdPatient([theirs, nobodys, mine])!.id, 'theirs');
    });

    // The febrile child waited behind every routine follow-up before them.
    test('the urgent are seen first within their state, then priority, then routine', () {
      final routine = _visit('routine', at: _at);
      final priority = _visit('priority', at: _at.add(const Duration(minutes: 5)))
          .copyWith(opdPriority: OpdPriority.priority);
      final urgent = _visit('urgent', at: _at.add(const Duration(minutes: 10)))
          .copyWith(opdPriority: OpdPriority.urgent);
      final called = _visit('called', called: _at);
      final queue = [routine, priority, urgent, called]..sort(compareOpdQueue);
      expect(queue.map((v) => v.id), ['called', 'urgent', 'priority', 'routine']);
      expect(nextOpdPatient([routine, priority, urgent])!.id, 'urgent');
    });

    test('times read on the hospital\'s clock', () {
      // 22:30 UTC is 01:30 the next morning at UTC+3.
      final v = _visit('w', at: DateTime.utc(2026, 10, 6, 22, 30));
      expect(
        opdVisitTimeLine(v, now: DateTime.utc(2026, 10, 6, 22, 40), offset: const Duration(hours: 3)),
        startsWith('Arrived 01:30'),
      );
    });

    test(
      'the next patient is the one ready longest, else the one waiting longest',
      () {
        expect(nextOpdPatient([_visit('booked', booked: true)]), isNull);
        expect(
          nextOpdPatient([
            _visit('waited', at: _at),
            _visit('in', called: _at),
          ])!.id,
          'waited',
        );
        expect(
          nextOpdPatient([
            _visit('waited', at: _at),
            _visit(
              'ready',
              at: _at.add(const Duration(minutes: 30)),
              ready: _at.add(const Duration(minutes: 40)),
            ),
          ])!.id,
          'ready',
        );
      },
    );

    test('a missed booking is listed until it is rebooked or closed', () {
      final missed = _visit(
        'missed',
        booked: true,
        noShow: true,
        clinicId: 'c1',
      );
      final old = _visit(
        'old',
        booked: true,
        noShow: true,
        clinicId: 'c1',
        at: _at.subtract(const Duration(days: 120)),
        patientId: 'p2',
      );
      expect(missedOpdVisits([missed]).map((v) => v.id), ['missed']);
      // Too far back.
      expect(
        missedOpdVisits([old], since: _at.subtract(const Duration(days: 90))),
        isEmpty,
      );
      // Rebooked at the same clinic.
      final rebooked = _visit(
        'again',
        booked: true,
        clinicId: 'c1',
        at: _at.add(const Duration(days: 7)),
      );
      expect(missedOpdVisits([missed, rebooked]), isEmpty);
      // A later visit cancelled - booked in error - is no rebooking.
      final bookedInError = _visit(
        'error',
        booked: true,
        clinicId: 'c1',
        at: _at.add(const Duration(days: 7)),
        cancelled: _at,
      );
      expect(missedOpdVisits([missed, bookedInError]).map((v) => v.id), ['missed']);
      // A visit at another clinic does not stand in for it.
      final elsewhere = _visit(
        'other',
        clinicId: 'c2',
        at: _at.add(const Duration(days: 1)),
      );
      expect(missedOpdVisits([missed, elsewhere]).map((v) => v.id), ['missed']);
      // Missed twice: the latest only.
      final missedAgain = _visit(
        'missed-again',
        booked: true,
        noShow: true,
        clinicId: 'c1',
        at: _at.add(const Duration(days: 7)),
      );
      expect(missedOpdVisits([missed, missedAgain]).map((v) => v.id), [
        'missed-again',
      ]);
      // Closed: cancelled, so no longer a no-show.
      expect(
        missedOpdVisits([
          _visit('closed', booked: true, cancelled: _at, clinicId: 'c1'),
        ]),
        isEmpty,
      );
    });

    test(
      'a return is booked for the clinic\'s next session, at its opening',
      () {
        final clinic = OutpatientClinic(
          id: 'c1',
          name: 'Surgical OPD',
          code: 'SOPD',
          availableDays: const [1, 3], // Monday, Wednesday
          startTime: '08:30',
          endTime: '13:00',
          createdAt: _at,
        );
        // Tuesday 6 Oct 2026 -> Wednesday 7 Oct, 08:30.
        expect(
          clinic.nextSessionFrom(DateTime(2026, 10, 6, 15)),
          DateTime(2026, 10, 7, 8, 30),
        );
        // A session day itself.
        expect(
          clinic.nextSessionFrom(DateTime(2026, 10, 12)),
          DateTime(2026, 10, 12, 8, 30),
        );
        // An opening time it cannot read leaves the time as it was.
        expect(
          clinic
              .copyWith(startTime: 'morning')
              .nextSessionFrom(DateTime(2026, 10, 7, 11)),
          DateTime(2026, 10, 7, 11),
        );
      },
    );

    test('a wait is long, then too long; a ready patient sooner', () {
      final arrived = _visit('w', at: _at);
      expect(opdWaitLevel(arrived, now: _at.add(const Duration(minutes: 29))), OpdWaitLevel.ok);
      expect(opdWaitLevel(arrived, now: _at.add(const Duration(minutes: 30))), OpdWaitLevel.long);
      expect(opdWaitLevel(arrived, now: _at.add(const Duration(minutes: 60))), OpdWaitLevel.tooLong);

      final ready = _visit('r', at: _at, ready: _at);
      expect(opdWaitLevel(ready, now: _at.add(const Duration(minutes: 10))), OpdWaitLevel.long);
      expect(opdWaitLevel(ready, now: _at.add(const Duration(minutes: 20))), OpdWaitLevel.tooLong);

      // Being seen, or still to come, is not waiting.
      final inRoom = _visit('i', at: _at, called: _at);
      expect(opdWaitLevel(inRoom, now: _at.add(const Duration(hours: 3))), OpdWaitLevel.ok);
      expect(opdWaitLevel(_visit('b', booked: true, at: _at), now: _at.add(const Duration(hours: 3))),
          OpdWaitLevel.ok);
    });

    test('a wait reads in minutes, then hours', () {
      expect(
        opdWaitLabel(_at, now: _at.add(const Duration(minutes: 8))),
        '8 min',
      );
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
      return (await db.getEncountersStream('p1').first).firstWhere(
        (e) => e.id == id,
      );
    }

    Future<ClinicalService> reload(String id) async =>
        (await db.getEncountersStream('p1').first).firstWhere(
          (e) => e.id == id,
        );

    setUp(() => db = MockDatabaseService());

    test(
      'checking a booking in files it at the arrival and keeps what it was booked for',
      () async {
        final bookedFor = DateTime.now().add(const Duration(days: 1));
        final v = await add(_visit('', booked: true, at: bookedFor));
        expect(
          await db.setOpdVisitState(v.id, OpdVisitState.waiting),
          OpdVisitState.waiting,
        );
        final now = await reload(v.id);
        expect(now.isAdmissionScheduled, isFalse);
        expect(now.timestamp.isBefore(bookedFor), isTrue);
        expect(now.bookedFor, bookedFor);
      },
    );

    test('calling in, and sending back to the queue', () async {
      final v = await add(_visit(''));
      expect(
        await db.setOpdVisitState(v.id, OpdVisitState.inConsultation),
        OpdVisitState.inConsultation,
      );
      expect((await reload(v.id)).consultStartedAt, isNotNull);
      expect(
        await db.setOpdVisitState(v.id, OpdVisitState.waiting),
        OpdVisitState.waiting,
      );
      expect((await reload(v.id)).consultStartedAt, isNull);
    });

    test(
      'rooming: ready in a room, back to waiting clears it, the consultation keeps it',
      () async {
        final v = await add(_visit(''));
        expect(
          await db.setOpdVisitState(
            v.id,
            OpdVisitState.ready,
            room: ' Room 2 ',
          ),
          OpdVisitState.ready,
        );
        var now = await reload(v.id);
        expect(now.readyAt, isNotNull);
        expect(now.opdRoom, 'Room 2');
        expect(opdVisitTimeLine(now), contains('ready in Room 2'));

        // Moved to another room; still ready since the first time.
        final readySince = now.readyAt;
        expect(
          await db.setOpdVisitState(v.id, OpdVisitState.ready, room: 'Room 3'),
          OpdVisitState.ready,
        );
        now = await reload(v.id);
        expect(now.opdRoom, 'Room 3');
        expect(now.readyAt, readySince);

        // Called in, and sent back: still roomed.
        await db.setOpdVisitState(v.id, OpdVisitState.inConsultation);
        expect(
          await db.setOpdVisitState(v.id, OpdVisitState.waiting),
          OpdVisitState.ready,
        );

        // Back to the waiting room.
        expect(
          await db.setOpdVisitState(v.id, OpdVisitState.waiting),
          OpdVisitState.waiting,
        );
        now = await reload(v.id);
        expect(now.readyAt, isNull);
        expect(now.opdRoom, isNull);
      },
    );

    test('a booked patient roomed at the desk is checked in too', () async {
      final bookedFor = DateTime.now().add(const Duration(hours: 2));
      final v = await add(_visit('', booked: true, at: bookedFor));
      expect(
        await db.setOpdVisitState(v.id, OpdVisitState.ready),
        OpdVisitState.ready,
      );
      final now = await reload(v.id);
      expect(now.bookedFor, bookedFor);
      expect(now.isAdmissionScheduled, isFalse);
    });

    test(
      'a no-show records when; a ready patient who leaves is cancelled',
      () async {
        final booked = await add(_visit('', booked: true));
        await db.setOpdVisitState(booked.id, OpdVisitState.noShow);
        expect((await reload(booked.id)).noShowAt, isNotNull);

        final ready = await add(_visit(''));
        await db.setOpdVisitState(ready.id, OpdVisitState.ready);
        expect(
          await db.setOpdVisitState(
            ready.id,
            OpdVisitState.cancelled,
            reason: 'Left without being seen',
          ),
          OpdVisitState.cancelled,
        );
      },
    );

    test(
      'only a booking is a no-show, and a late arrival is still seen',
      () async {
        final waiting = await add(_visit(''));
        expect(
          () => db.setOpdVisitState(waiting.id, OpdVisitState.noShow),
          throwsA(isA<StateError>()),
        );
        final booked = await add(_visit('', booked: true));
        expect(
          await db.setOpdVisitState(booked.id, OpdVisitState.noShow),
          OpdVisitState.noShow,
        );
        expect(
          await db.setOpdVisitState(booked.id, OpdVisitState.inConsultation),
          OpdVisitState.inConsultation,
        );
      },
    );

    test('a cancellation needs a reason, and can be undone', () async {
      final v = await add(_visit('', booked: true));
      expect(
        () => db.setOpdVisitState(v.id, OpdVisitState.cancelled),
        throwsA(isA<StateError>()),
      );
      expect(
        await db.setOpdVisitState(
          v.id,
          OpdVisitState.cancelled,
          reason: 'Booked in error',
        ),
        OpdVisitState.cancelled,
      );
      expect((await reload(v.id)).cancelReason, 'Booked in error');
      expect(await db.restoreOpdVisit(v.id), OpdVisitState.booked);
    });

    test('a visit opened in error is closed while nothing clinical is on it', () async {
      final empty = await add(_visit(''));
      await db.setOpdVisitState(empty.id, OpdVisitState.inConsultation);
      expect(
        await db.setOpdVisitState(empty.id, OpdVisitState.cancelled, reason: 'Opened in error'),
        OpdVisitState.cancelled,
      );

      final seen = await add(_visit(''));
      await db.setOpdVisitState(seen.id, OpdVisitState.inConsultation);
      await db.addDiagnosis(DiagnosisModel(
        id: '',
        patientId: 'p1',
        encounterId: seen.id,
        scope: DiagnosisScope.encounter,
        diagnosisName: 'Cellulitis',
        stage: DiagnosisStage.working,
        status: DiagnosisClinicalStatus.active,
        diagnosedById: 'u1',
        diagnosedByName: 'Dr Omar',
        createdAt: _at,
        updatedAt: _at,
      ));
      expect(
        () => db.setOpdVisitState(seen.id, OpdVisitState.cancelled, reason: 'Opened in error'),
        throwsA(isA<StateError>()),
      );
    });

    test('a visit\'s reason is its latest complaint that says something', () async {
      final v = await add(_visit(''));
      Future<void> complaint(String text, DateTime at) => db.addClinicalEntry(ClinicalEntry(
            id: '',
            encounterId: v.id,
            patientId: 'p1',
            type: ClinicalEntryType.initialAssessment,
            authorId: 'u1',
            authorName: 'Nurse',
            authorRole: 'nurse',
            createdAt: at,
            initialAssessment: InitialAssessmentData(
              chiefComplaint: text,
              hpi: '',
              pastMedicalHistory: '',
              physicalExam: PhysicalExamData(generalAppearance: ''),
            ),
          ));
      await complaint('Fever for 3 days', _at);
      await complaint('Fever and cough', _at.add(const Duration(minutes: 10)));
      await complaint('  ', _at.add(const Duration(minutes: 20)));
      expect(await db.getOpdVisitReasons([v.id, 'none']), {v.id: 'Fever and cough'});

      // Written on the wrong patient and withdrawn: not the reason
      // (20261223200004).
      await complaint('Wrong patient: chest pain', _at.add(const Duration(minutes: 30)));
      final wrong = (await db.getClinicalEntriesStream(v.id).first)
          .firstWhere((e) => e.initialAssessment?.chiefComplaint.startsWith('Wrong') ?? false);
      await db.markNoteEnteredInError(wrong.id, 'Wrong patient');
      expect(await db.getOpdVisitReasons([v.id]), {v.id: 'Fever and cough'});
    });

    group('tests for the next visit', () {
      Future<String> signOffWithCbc({DateTime? returnOn}) async {
        final followUp = returnOn ?? _at.add(const Duration(days: 14));
        final v = await add(_visit(''));
        await db.setOpdVisitState(v.id, OpdVisitState.inConsultation);
        await db.signOffOpdVisit(
          encounterId: v.id,
          patientId: 'p1',
          order: DispositionActionOrder(
            id: '',
            patientId: 'p1',
            encounterId: v.id,
            planId: '',
            createdAt: _at,
            updatedAt: _at,
            disposition: EncounterDisposition.scheduleOpd,
            followUpDate: followUp,
          ),
          opdFollowUpDate: followUp,
          executedById: 'dr1',
          nextVisitOrders: heldUntil([
            LabActionOrder(
              id: '',
              patientId: 'p1',
              encounterId: v.id,
              planId: '',
              createdAt: _at,
              updatedAt: _at,
              tests: const ['CBC'],
            ),
          ], 'Arrival for the next visit'),
        );
        return (await reload(v.id)).followUpEncounterId!;
      }

      Future<List<LabActionOrder>> labsOn(String encounterId) async =>
          (await db.getActionsForEncounterStream(encounterId).first).whereType<LabActionOrder>().toList();

      test('are held on the return visit, and start as it is checked in', () async {
        final returnVisit = await signOffWithCbc();
        var cbc = (await labsOn(returnVisit)).single;
        expect(cbc.isHeld, isTrue);
        expect(cbc.releaseOn, 'arrival');

        await db.setOpdVisitState(returnVisit, OpdVisitState.waiting);
        cbc = (await labsOn(returnVisit)).single;
        expect(cbc.isHeld, isFalse);
        expect(cbc.status, 'requested');
      });

      test('go with the return visit when it is cancelled', () async {
        final returnVisit = await signOffWithCbc();
        await db.setOpdVisitState(returnVisit, OpdVisitState.cancelled, reason: 'Patient cancelled');
        expect((await labsOn(returnVisit)).single.status, 'cancelled');
      });

      // A booking cancelled by mistake used to come back without what was
      // ordered for it (and on the server, not at all: 20261223200000).
      test('come back with the return visit when its cancellation is undone', () async {
        final returnVisit = await signOffWithCbc();
        await db.setOpdVisitState(returnVisit, OpdVisitState.cancelled, reason: 'Booked in error');
        expect(
          await db.restoreOpdVisit(returnVisit, expected: OpdVisitState.cancelled),
          OpdVisitState.booked,
        );
        final cbc = (await labsOn(returnVisit)).single;
        expect(cbc.isHeld, isTrue);
        expect(cbc.discontinueReason, isNull);
      });

      // A missed return visit, rebooked or seen on another visit, used to
      // keep its tests held where nothing would start them.
      test('follow the patient to the visit they arrive on, when the return visit was missed', () async {
        final yesterday = DateTime.now().subtract(const Duration(days: 1));
        final missed = await signOffWithCbc(returnOn: yesterday);
        await db.setOpdVisitState(missed, OpdVisitState.noShow);
        final today = await add(_visit('', booked: true, at: DateTime.now().add(const Duration(hours: 1))));

        await db.setOpdVisitState(today.id, OpdVisitState.waiting, expected: OpdVisitState.booked);

        expect(await labsOn(missed), isEmpty);
        final cbc = (await labsOn(today.id)).single;
        expect(cbc.isHeld, isFalse);
        expect(cbc.status, 'requested');
      });

      test('stay with a return visit booked for a later day', () async {
        final later = await signOffWithCbc(returnOn: DateTime.now().add(const Duration(days: 30)));
        final today = await add(_visit('', booked: true, at: DateTime.now().add(const Duration(hours: 1))));

        await db.setOpdVisitState(today.id, OpdVisitState.waiting);

        expect((await labsOn(later)).single.isHeld, isTrue);
        expect(await labsOn(today.id), isEmpty);
      });
    });

    // The board sends the state its card showed: a patient called in on
    // another device is not then cancelled as "Left unseen" from a card
    // still showing Waiting.
    test('a visit that moved since the screen showed it is not moved again', () async {
      final v = await add(_visit(''));
      await db.setOpdVisitState(v.id, OpdVisitState.inConsultation, expected: OpdVisitState.waiting);
      await expectLater(
        db.setOpdVisitState(
          v.id,
          OpdVisitState.cancelled,
          reason: 'Left unseen',
          expected: OpdVisitState.waiting,
        ),
        throwsA(isA<OpdVisitMoved>().having((e) => e.message, 'message', contains('now in consultation, not waiting'))),
      );
      expect((await reload(v.id)).opdState, OpdVisitState.inConsultation);
    });

    test('a walk-in starts the tests held for the patient\'s missed return visit', () async {
      Get.put<AuthService>(_SignedIn());
      addTearDown(Get.reset);
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      final v = await add(_visit(''));
      await db.setOpdVisitState(v.id, OpdVisitState.inConsultation);
      await db.signOffOpdVisit(
        encounterId: v.id,
        patientId: 'p1',
        order: DispositionActionOrder(
          id: '',
          patientId: 'p1',
          encounterId: v.id,
          planId: '',
          createdAt: _at,
          updatedAt: _at,
          disposition: EncounterDisposition.scheduleOpd,
          followUpDate: yesterday,
        ),
        opdFollowUpDate: yesterday,
        executedById: 'dr1',
        nextVisitOrders: heldUntil([
          LabActionOrder(
            id: '',
            patientId: 'p1',
            encounterId: v.id,
            planId: '',
            createdAt: _at,
            updatedAt: _at,
            tests: const ['CBC'],
          ),
        ], 'Arrival for the next visit'),
      );
      final missed = (await reload(v.id)).followUpEncounterId!;
      await db.setOpdVisitState(missed, OpdVisitState.noShow);

      // Created already arrived, as the desk's walk-in is.
      final walkIn = await add(_visit('', at: DateTime.now()));

      final labs = (await db.getActionsForEncounterStream(walkIn.id).first)
          .whereType<LabActionOrder>()
          .toList();
      expect(labs.single.status, 'requested');
    });

    // "My patients" missed every walk-in a doctor saw: its attending was the
    // clerk who registered it (20261223200003).
    test('the clinician who calls a walk-in in becomes its attending; a booked doctor keeps theirs', () async {
      Get.put<AuthService>(_SignedIn());
      addTearDown(Get.reset);
      final walkIn = await add(_visit('', at: DateTime.now(), attending: 'clerk', createdBy: 'clerk'));
      final booked = await add(_visit('', at: DateTime.now(), attending: 'drB', createdBy: 'clerk'));

      await db.setOpdVisitState(walkIn.id, OpdVisitState.inConsultation);
      await db.setOpdVisitState(booked.id, OpdVisitState.inConsultation);

      expect((await reload(walkIn.id)).attendingId, 'u1');
      expect((await reload(booked.id)).attendingId, 'drB');
    });

    test('a priority is set on a visit still to be seen, and not on one under way', () async {
      final v = await add(_visit(''));
      await db.setOpdPriority(v.id, OpdPriority.urgent);
      expect((await reload(v.id)).opdPriority, OpdPriority.urgent);
      await db.setOpdPriority(v.id, null);
      expect((await reload(v.id)).opdPriority, isNull);

      await db.setOpdVisitState(v.id, OpdVisitState.inConsultation);
      expect(() => db.setOpdPriority(v.id, OpdPriority.urgent), throwsA(isA<StateError>()));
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

  group('a walk-in beside a visit the clinic already has', () {
    final now = DateTime(2026, 10, 8, 10);

    test('one the patient is already checked in on comes first', () {
      final booked = _visit('booked', booked: true, at: now, clinicId: 'c1');
      final here = _visit('here', at: now.subtract(const Duration(hours: 1)), clinicId: 'c2');
      expect(
        opdVisitBesideWalkIn([booked, here], patientId: 'p1', clinicId: 'c1', now: now)?.id,
        'here',
      );
    });

    test('else a booking or a missed visit due by today, at the chosen clinic first', () {
      final otherClinic = _visit('other', booked: true, at: now, clinicId: 'c2');
      final missed = _visit('missed', booked: true, noShow: true,
          at: now.subtract(const Duration(days: 3)), clinicId: 'c1');
      expect(
        opdVisitBesideWalkIn([otherClinic, missed], patientId: 'p1', clinicId: 'c1', now: now)?.id,
        'missed',
      );
    });

    test('not a booking for a later day, a closed visit, or someone else\'s', () {
      final later = _visit('later', booked: true, at: now.add(const Duration(days: 2)), clinicId: 'c1');
      final cancelled = _visit('cancelled', booked: true, at: now, cancelled: now, clinicId: 'c1');
      final done = _visit('done', at: now, discharged: now, clinicId: 'c1');
      final theirs = _visit('theirs', booked: true, at: now, patientId: 'p2', clinicId: 'c1');
      expect(
        opdVisitBesideWalkIn([later, cancelled, done, theirs], patientId: 'p1', clinicId: 'c1', now: now),
        isNull,
      );
    });
  });

  group('the day on the board', () {
    final today = DateTime(2026, 10, 8);
    DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);
    List<String> board(List<ClinicalService> visits, {bool keep = true}) => [
          for (final v in opdVisitsOnBoard(
            visits,
            from: today,
            to: today.add(const Duration(days: 1)),
            dayOf: dayOf,
            keepStillHere: keep,
          ))
            v.id,
        ];

    test('keeps a patient still here from yesterday, and not one who has gone', () {
      final lateArrival = _visit('late', at: DateTime(2026, 10, 7, 23, 40));
      final unsigned = _visit('unsigned', at: DateTime(2026, 10, 7, 15), called: DateTime(2026, 10, 7, 15, 30));
      final gone = _visit('gone', at: DateTime(2026, 10, 7, 9), discharged: DateTime(2026, 10, 7, 10));
      final missed = _visit('missed', booked: true, noShow: true, at: DateTime(2026, 10, 7, 9));
      final todays = _visit('today', at: DateTime(2026, 10, 8, 8));
      expect(board([lateArrival, unsigned, gone, missed, todays]), ['unsigned', 'late', 'today']);
    });

    test('another day\'s board does not keep them', () {
      final lateArrival = _visit('late', at: DateTime(2026, 10, 7, 23, 40));
      expect(board([lateArrival], keep: false), isEmpty);
    });
  });
}
