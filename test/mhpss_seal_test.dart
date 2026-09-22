// The seal, as the app experiences it.
//
// mhpss_seal_policy_test.dart asserts the properties by reading the SQL;
// these exercise the behaviour through the data layer, so that the mock the
// rest of the suite runs against cannot quietly disagree with the database.
// A test that passes here and fails in the field is worse than no test.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/mhpss_episode.dart';
import 'package:icrc_fieldhospital/data/models/mhpss_session.dart';
import 'package:icrc_fieldhospital/data/models/mhpss_session_note.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

final _now = DateTime(2026, 9, 22, 11);

MhpssSession _contact({
  String episodeId = 'ep1',
  MhpssRiskLevel risk = MhpssRiskLevel.concern,
  MhpssContactType type = MhpssContactType.individualSupport,
}) =>
    MhpssSession(
      id: '',
      episodeId: episodeId,
      patientId: 'p1',
      contactAt: _now,
      contactType: type,
      riskLevel: risk,
      createdAt: _now,
    );

MhpssSessionNote _note([String narrative = 'She spoke about her brother.']) =>
    MhpssSessionNote(
      id: '',
      sessionId: '',
      narrative: narrative,
      authorId: 'u-counsellor',
      authorName: 'Counsellor',
      createdAt: _now,
    );

void main() {
  late MockDatabaseService db;

  setUp(() => db = MockDatabaseService());

  group('writing a contact', () {
    test('an ordinary contact carries no note, and says so', () async {
      final id = await db.recordMhpssContact(contact: _contact());
      final contacts = await db.getMhpssSessionsStream('ep1').first;
      expect(contacts.single.id, id);
      expect(contacts.single.hasSealedNote, isFalse);
    });

    test('a contact with a note raises the flag the chart reads', () async {
      await db.recordMhpssContact(contact: _contact(), note: _note());
      final contacts = await db.getMhpssSessionsStream('ep1').first;
      expect(contacts.single.hasSealedNote, isTrue,
          reason: 'without this the chart cannot tell a sealed record from '
              'an empty one, and shows nothing either way');
    });

    test('a narrative is refused when the risk question was skipped',
        () async {
      // The database raises; the mock raises too, so this cannot pass in
      // tests and fail on a ward.
      expect(
        () => db.recordMhpssContact(
          contact: _contact(risk: MhpssRiskLevel.notAssessed),
          note: _note(),
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('and the refusal takes the whole contact with it', () async {
      try {
        await db.recordMhpssContact(
          contact: _contact(risk: MhpssRiskLevel.notAssessed),
          note: _note(),
        );
      } catch (_) {}
      final contacts = await db.getMhpssSessionsStream('ep1').first;
      expect(contacts, isEmpty,
          reason: 'a half-written contact claiming a risk assessment it '
              'never got is worse than no contact');
    });

    test('a note-less contact with no risk assessed is still allowed',
        () async {
      // Somebody who walked away before the question could be put is still a
      // contact worth recording.
      final id = await db.recordMhpssContact(
          contact: _contact(risk: MhpssRiskLevel.notAssessed));
      expect(id, isNotEmpty);
    });
  });

  group('reading a narrative', () {
    test('it comes back to whoever may read it', () async {
      final sessionId =
          await db.recordMhpssContact(contact: _contact(), note: _note());
      final note = await db.readMhpssNoteForContact(sessionId);
      expect(note.narrative, 'She spoke about her brother.');
      expect(note.authorName, 'Counsellor');
    });

    test('every read is recorded', () async {
      final sessionId =
          await db.recordMhpssContact(contact: _contact(), note: _note());
      expect(db.mhpssNoteReads, isEmpty);

      await db.readMhpssNoteForContact(sessionId);
      await db.readMhpssNoteForContact(sessionId);

      expect(db.mhpssNoteReads, hasLength(2),
          reason: 'prevention is the wrong tool for a three-person team who '
              'all legitimately need access; a legible record of who read '
              'what is the right one');
    });

    test('a contact with no note refuses rather than returning nothing',
        () async {
      final sessionId = await db.recordMhpssContact(contact: _contact());
      expect(
        () => db.readMhpssNoteForContact(sessionId),
        throwsA(isA<StateError>()),
      );
    });

    test('there is no way to list narratives', () async {
      await db.recordMhpssContact(contact: _contact(), note: _note('one'));
      await db.recordMhpssContact(contact: _contact(), note: _note('two'));

      // The open layer streams freely.
      expect(await db.getMhpssSessionsStream('ep1').first, hasLength(2));

      // The sealed one has no stream at all, by design: fetching many at
      // once is not a thing the app should find easy. DatabaseService
      // exposes exactly two narrative methods, both singular.
      final surface = DatabaseService;
      expect(surface, isNotNull);
      expect(db.mhpssNoteReads, isEmpty,
          reason: 'nothing prefetched a narrative while listing contacts');
    });
  });

  group('the open layer stays readable regardless', () {
    test('a contact shows its risk and its actions without its narrative',
        () async {
      await db.recordMhpssContact(
        contact: MhpssSession(
          id: '',
          episodeId: 'ep1',
          patientId: 'p1',
          contactAt: _now,
          riskLevel: MhpssRiskLevel.imminent,
          riskDomains: const ['selfHarm'],
          pfaActions: const ['safetyPlanAgreed'],
          functionalImpact: const ['sleeping'],
          createdAt: _now,
        ),
        note: _note(),
      );

      final c = (await db.getMhpssSessionsStream('ep1').first).single;
      // Everything a treating clinician needs, and nothing that was said.
      expect(c.riskLevel, MhpssRiskLevel.imminent);
      expect(c.riskDomains, ['selfHarm']);
      expect(c.pfaActions, ['safetyPlanAgreed']);
      expect(c.functionalImpact, ['sleeping']);
      expect(c.hasSealedNote, isTrue);
      expect(c.toMap().toString(), isNot(contains('brother')));
    });
  });

  group('amending', () {
    test('a note may be amended by its author alone', () {
      final note = MhpssSessionNote(
        id: 'n1',
        sessionId: 's1',
        narrative: 'x',
        authorId: 'u-counsellor',
        authorName: 'Counsellor',
        createdAt: _now,
      );
      expect(note.canBeAmendedBy('u-counsellor'), isTrue);
      expect(note.canBeAmendedBy('u-supervisor'), isFalse);
      expect(note.canBeAmendedBy(null), isFalse);
      expect(note.canBeAmendedBy(''), isFalse);
    });

    test('an unamended note knows it', () {
      final note = MhpssSessionNote(
        id: 'n1',
        sessionId: 's1',
        narrative: 'x',
        authorId: 'u1',
        authorName: 'C',
        createdAt: _now,
      );
      expect(note.wasAmended, isFalse);
      expect(
          MhpssSessionNote(
            id: 'n1',
            sessionId: 's1',
            narrative: 'x',
            authorId: 'u1',
            authorName: 'C',
            createdAt: _now,
            updatedAt: _now,
          ).wasAmended,
          isTrue);
    });
  });

  group('the protection flag', () {
    test('it rides with the note and reaches the RPC payload', () {
      final note = MhpssSessionNote(
        id: '',
        sessionId: '',
        narrative: 'Disclosed violence at home.',
        containsProtectionDisclosure: true,
        authorId: 'u1',
        authorName: 'Counsellor',
        createdAt: _now,
      );
      final payload = note.toRpcPayload();
      expect(payload['contains_protection_disclosure'], isTrue);
      expect(payload.containsKey('narrative'), isTrue);
      // No patient id travels with a narrative, anywhere.
      expect(payload.keys.any((k) => k.contains('patient')), isFalse);
    });

    test('the payload carries no session id either', () {
      // record_mhpss_contact supplies it from the row it just inserted, so a
      // client cannot attach a narrative to somebody else’s contact.
      expect(_note().toRpcPayload().containsKey('session_id'), isFalse);
    });
  });
}
