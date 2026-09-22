// Group work, and the distinction that makes it safe to record.
//
// A patient's own contact and a group's roster are different facts. The first
// says "this person was supported on Tuesday", which their treating team is
// meant to know. The second says "these eleven people were in the bereavement
// group together", which is a disclosure about eleven people to anyone who
// opens any one of their charts.
//
// So the chart keeps the contact and the roster stays inside MHPSS. These
// tests pin that split, the mandatory headcount, and the idempotency that
// stops a facilitator ticking a name twice from doubling somebody's record.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/mhpss_episode.dart';
import 'package:icrc_fieldhospital/data/models/mhpss_session.dart';
import 'package:icrc_fieldhospital/data/models/physio_session.dart';
import 'package:icrc_fieldhospital/data/models/therapy_group_session.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

final _now = DateTime(2026, 9, 22, 14);

TherapyGroupSession _group({
  TherapyDiscipline discipline = TherapyDiscipline.mhpss,
  TherapyGroupType type = TherapyGroupType.bereavement,
  int attendees = 11,
  String title = 'Bereavement group',
}) =>
    TherapyGroupSession(
      id: '',
      discipline: discipline,
      title: title,
      groupType: type,
      heldAt: _now,
      attendeeCount: attendees,
      createdAt: _now,
    );

void main() {
  late MockDatabaseService db;

  setUp(() => db = MockDatabaseService());

  group('the headcount is mandatory and the roster is not', () {
    test('a community meeting with nobody named is a complete record',
        () async {
      // Forty displaced people under a tarpaulin. None registered, several
      // not patients of this hospital at all. Demanding a roster would mean
      // inventing patient records or not recording the work.
      final id = await db.addTherapyGroupSession(_group(
        type: TherapyGroupType.communityMeeting,
        attendees: 40,
        title: 'Displacement support',
      ));

      final roster = await db.getTherapyGroupAttendanceStream(id).first;
      expect(roster, isEmpty);

      final groups = await db
          .getTherapyGroupSessionsStream(TherapyDiscipline.mhpss)
          .first;
      expect(groups.single.attendeeCount, 40);
    });

    test('the anonymous remainder is the headcount less the names', () {
      final g = _group(attendees: 11);
      expect(g.anonymousCount(3), 8);
      expect(g.hasNamedAttendees(3), isTrue);
      expect(g.hasNamedAttendees(0), isFalse);
    });

    test('a roster longer than the headcount never reports a negative', () {
      // Somebody mistyped the count. Propagating a negative into whatever
      // reads this would turn one slip into a wrong report.
      expect(_group(attendees: 2).anonymousCount(5), 0);
    });

    test('a caller who cannot see the roster is not told one exists', () {
      // An MHPSS roster is invisible outside MHPSS, so that caller passes 0
      // and must conclude nothing — which is correct.
      expect(_group(attendees: 11).hasNamedAttendees(0), isFalse);
    });
  });

  group('naming a patient', () {
    test('writes their own contact on their own chart', () async {
      final groupId = await db.addTherapyGroupSession(_group());
      final contactId = await db.addGroupAttendee(
        groupSessionId: groupId,
        patientId: 'p1',
        episodeId: 'ep1',
        riskLevel: MhpssRiskLevel.none,
      );

      expect(contactId, isNotNull);
      final contacts = await db.getMhpssSessionsStream('ep1').first;
      expect(contacts.single.contactType, MhpssContactType.group);
      expect(contacts.single.isGroupContact, isTrue);
      expect(contacts.single.groupSessionId, groupId);
    });

    test('a physio class writes a physio contact, not an MHPSS one', () async {
      final groupId = await db.addTherapyGroupSession(
          _group(discipline: TherapyDiscipline.physio,
              type: TherapyGroupType.gaitClass, title: 'Gait class'));
      await db.addGroupAttendee(
          groupSessionId: groupId, patientId: 'p1', episodeId: 'pep1');

      final physio = await db.getPhysioSessionsStream('pep1').first;
      expect(physio.single.sessionType, PhysioSessionType.group);
      expect(physio.single.isGroupContact, isTrue);
      expect(await db.getMhpssSessionsStream('pep1').first, isEmpty);
    });

    test('naming the same person three times leaves one of everything',
        () async {
      // A facilitator working down a list ticks a name twice. That must not
      // double the patient's contact log.
      final groupId = await db.addTherapyGroupSession(_group());
      final first = await db.addGroupAttendee(
          groupSessionId: groupId, patientId: 'p1', episodeId: 'ep1');
      final second = await db.addGroupAttendee(
          groupSessionId: groupId, patientId: 'p1', episodeId: 'ep1');
      final third = await db.addGroupAttendee(
          groupSessionId: groupId, patientId: 'p1', episodeId: 'ep1');

      expect(second, first);
      expect(third, first);
      expect(await db.getTherapyGroupAttendanceStream(groupId).first,
          hasLength(1));
      expect(await db.getMhpssSessionsStream('ep1').first, hasLength(1));
    });

    test('somebody with no case file gets a roster entry and no contact',
        () async {
      // Inventing an episode to hold a single attendance would put them on a
      // caseload nobody is carrying.
      final groupId = await db.addTherapyGroupSession(_group());
      final contactId =
          await db.addGroupAttendee(groupSessionId: groupId, patientId: 'p2');

      expect(contactId, isNull);
      final roster = await db.getTherapyGroupAttendanceStream(groupId).first;
      expect(roster.single.patientId, 'p2');
      expect(roster.single.producesContact, isFalse);
    });

    test('a group that does not exist is refused', () async {
      expect(
        () => db.addGroupAttendee(
            groupSessionId: 'nope', patientId: 'p1', episodeId: 'ep1'),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('the group record carries nothing about one person', () {
    test('a session is never an encounter', () {
      // The session did not happen to one patient, so there is no visit it
      // could belong to.
      expect(_group().toMap().containsKey('encounterId'), isFalse);
      expect(_group().toMap().containsKey('patientId'), isFalse);
    });

    test('the migration gives the group table no patient column', () {
      final sql = File(
        'supabase/migrations/20260922600000_therapy_group_sessions.sql',
      ).readAsStringSync();
      final table = RegExp(
        r'create table if not exists public\.therapy_group_sessions \((.*?)\n\);',
        dotAll: true,
      ).firstMatch(sql);
      expect(table, isNotNull);
      expect(table!.group(1), isNot(contains('patient_id')));
      expect(table.group(1), isNot(contains('encounter_id')));
    });

    test('an MHPSS roster is gated strictly, a physio roster is not', () {
      final sql = File(
        'supabase/migrations/20260922600000_therapy_group_sessions.sql',
      ).readAsStringSync();
      final policy = RegExp(
        r'create policy therapy_group_attendance_select(.*?);',
        dotAll: true,
      ).firstMatch(sql);
      expect(policy, isNotNull);
      // Physio attendance passes on the discipline alone; anything else needs
      // the strict MHPSS check or the named safety contact.
      expect(policy!.group(0), contains("g.discipline = 'physio'"));
      expect(policy.group(0), contains('has_permission_strict'));
      expect(policy.group(0), contains('safety_contact_id = auth.uid()'));
    });

    test('deleting a group does not delete the contacts that happened in it',
        () {
      final sql = File(
        'supabase/migrations/20260922600000_therapy_group_sessions.sql',
      ).readAsStringSync();
      // The patient was still seen.
      expect(sql, contains('on delete set null'));
      expect(
        RegExp(r'group_session_id uuid\s+references public\.therapy_group_sessions \(id\) on delete cascade')
            .hasMatch(sql),
        isFalse,
      );
    });
  });

  group('group types', () {
    test('each discipline is offered its own kinds first', () {
      final physio = TherapyGroupType.forDiscipline(TherapyDiscipline.physio);
      expect(physio.first.usualDiscipline, TherapyDiscipline.physio);

      final mhpss = TherapyGroupType.forDiscipline(TherapyDiscipline.mhpss);
      expect(mhpss.first.usualDiscipline, TherapyDiscipline.mhpss);

      // But every kind stays reachable: a physiotherapist runs carer training
      // and so does a counsellor.
      expect(physio, hasLength(TherapyGroupType.values.length));
      expect(mhpss, hasLength(TherapyGroupType.values.length));
    });

    test('an unknown kind or discipline falls back rather than throwing', () {
      expect(TherapyGroupType.fromString('drumming'), TherapyGroupType.other);
      expect(TherapyDiscipline.fromWire('occupational'),
          TherapyDiscipline.physio);
    });

    test('a session survives a round trip', () {
      final g = _group().copyWith(
        topics: const ['grief', 'sleep'],
        location: 'Tent 4',
        facilitatorName: 'A. Mwangi',
      );
      final back = TherapyGroupSession.fromMap(g.toMap());
      expect(back.discipline, TherapyDiscipline.mhpss);
      expect(back.groupType, TherapyGroupType.bereavement);
      expect(back.attendeeCount, 11);
      expect(back.topics, ['grief', 'sleep']);
      expect(back.location, 'Tent 4');
    });
  });
}
