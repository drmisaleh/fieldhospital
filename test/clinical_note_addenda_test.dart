// Phase 4a of the clinical note composer (docs/clinical-note-composer-design.md).
//
// Phase 0 made a signed note immutable and shipped one way to correct one:
// retract the whole thing. That is right for a note written on the wrong
// patient and far too blunt for a result that arrived after signing. An
// addendum is the other path — a note of its own, pointing at its parent,
// leaving the parent untouched.
//
// What these guard is that "untouched" stays literally true, and that the
// three shapes of nonsense an addendum could take are all refused.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

final Directory migrations = Directory('supabase/migrations');

List<File> sqlFiles() {
  final files = migrations
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.sql'))
      .toList();
  files.sort((a, b) => a.path.compareTo(b.path));
  return files;
}

String addendaMigration() => File(
      'supabase/migrations/20260923500000_clinical_note_addenda.sql',
    ).readAsStringSync();

String liveBodyOf(String functionName) {
  final signature = 'create or replace function public.$functionName(';
  for (final file in sqlFiles().reversed) {
    final source = file.readAsStringSync();
    final start = source.indexOf(signature);
    if (start < 0) continue;
    final end = source.indexOf('\n\$\$;', start);
    return end < 0 ? source.substring(start) : source.substring(start, end + 4);
  }
  fail('No definition of $functionName found in supabase/migrations');
}

ClinicalEntry draft({String id = 'n1'}) => ClinicalEntry(
      id: id,
      encounterId: 'e1',
      patientId: 'p1',
      type: ClinicalEntryType.genericNote,
      authorId: 'u1',
      authorName: 'Dr A',
      authorRole: 'doctor',
      createdAt: DateTime(2026, 9, 22, 9),
      genericNote: GenericNoteData(title: 'Note', content: 'original text'),
    );

void main() {
  group('1. the parent is not touched, literally', () {
    test('the function never updates a note', () {
      final body = liveBodyOf('add_note_addendum');

      expect(body.contains('update public.clinical_entries'), isFalse,
          reason: 'the whole reason for appending rather than amending is '
              'that the signed row does not change');
      expect(body, contains('insert into public.clinical_entries'));
    });

    test('the migration refuses to deploy if that ever changes', () {
      expect(addendaMigration(),
          contains('the parent must stay immutable'));
    });

    test('the child carries the parent and a reason', () {
      final body = liveBodyOf('add_note_addendum');
      expect(body, contains('parent_note_id'));
      expect(body, contains('addendum_reason'));
    });
  });

  group('2. an addendum that would say nothing is refused', () {
    test('a blank reason, in the function and in a constraint', () {
      expect(liveBodyOf('add_note_addendum'), contains("btrim(p_reason) = ''"));
      // Belt and braces: the function is not the only way a row could arrive.
      expect(addendaMigration(),
          contains('clinical_entries_addendum_reason_check'));
    });

    test('a draft parent — that is editing, not appending', () {
      expect(liveBodyOf('add_note_addendum'),
          contains("v_parent.status = 'draft'"));
    });

    test('a retracted parent — it would imply the note still stands', () {
      expect(liveBodyOf('add_note_addendum'),
          contains("v_parent.status = 'entered_in_error'"));
    });

    test('an addendum to an addendum — a chain would have to be walked', () {
      expect(liveBodyOf('add_note_addendum'),
          contains('v_parent.parent_note_id is not null'));
    });

    test('the reason constraint is symmetric', () {
      // A reason without a parent is as wrong as a parent without a reason:
      // it would show an addendum banner on a note that is not one.
      expect(addendaMigration(),
          contains('parent_note_id is null and addendum_reason is null'));
    });
  });

  group('3. the lifecycle reached Dart without becoming writable', () {
    test('status parses from the codes the database holds', () {
      expect(ClinicalNoteStatus.fromString('signed'),
          equals(ClinicalNoteStatus.signed));
      expect(ClinicalNoteStatus.fromString('entered_in_error'),
          equals(ClinicalNoteStatus.enteredInError));
      expect(ClinicalNoteStatus.fromString(null),
          equals(ClinicalNoteStatus.draft));
      // Round-trips, since this is the stored value.
      for (final s in ClinicalNoteStatus.values) {
        expect(ClinicalNoteStatus.fromString(s.code), equals(s));
      }
    });

    test('an unknown status reads as draft, not as signed', () {
      // Failing closed here means an unrecognised value is treated as
      // unfinished rather than as attested.
      expect(ClinicalNoteStatus.fromString('something_new'),
          equals(ClinicalNoteStatus.draft));
    });

    test('no lifecycle column is ever written back to the row', () {
      final source =
          File('lib/data/services/supabase_database_service.dart')
              .readAsStringSync();

      // _clinicalEntryToRow builds the written row. Anything server-owned
      // appearing there would be a client asserting its own signature.
      final toRow = source.substring(
        source.indexOf('static Map<String, dynamic> _clinicalEntryToRow'),
        source.indexOf('static ClinicalEntry _clinicalEntryFromRow'),
      );
      for (final column in [
        "'status':",
        "'signed_at':",
        "'signed_by_id':",
        "'author_profile_id':",
        "'parent_note_id':",
      ]) {
        expect(toRow.contains(column), isFalse,
            reason: '$column is written by the client; the server owns it');
      }
    });

    test('but they are all read back, and none falls into the payload', () {
      final source =
          File('lib/data/services/supabase_database_service.dart')
              .readAsStringSync();

      // Anything absent from the common-key list is swept into `payload`, so
      // a field added to the model and forgotten there is silently buried
      // inside the note body.
      final serverOwned = RegExp(
        r'_clinicalEntryServerOwnedKeys = \[(.*?)\];',
        dotAll: true,
      ).firstMatch(source);
      expect(serverOwned, isNotNull);

      for (final key in [
        'status',
        'signedAt',
        'cosignedAt',
        'parentNoteId',
        'addendumReason',
        'errorReason',
        'createdFromId',
        'authorProfileId',
      ]) {
        expect(serverOwned!.group(1), contains("'$key'"));
      }
    });
  });

  group('4. the mock refuses what the server refuses', () {
    late DatabaseService db;

    setUp(() {
      Get.reset();
      db = MockDatabaseService();
    });

    Future<ClinicalEntry> signedNote() async {
      await db.addClinicalEntry(draft());
      return db.signClinicalNote('n1');
    }

    test('signing twice', () async {
      await signedNote();
      expect(db.signClinicalNote('n1'), throwsStateError);
    });

    test('appending to a draft', () async {
      await db.addClinicalEntry(draft());
      expect(
        db.addNoteAddendum(parentNoteId: 'n1', reason: 'late result'),
        throwsStateError,
      );
    });

    test('appending with no reason', () async {
      await signedNote();
      expect(
        db.addNoteAddendum(parentNoteId: 'n1', reason: '   '),
        throwsStateError,
      );
    });

    test('appending to a retracted note', () async {
      await signedNote();
      await db.markNoteEnteredInError('n1', 'wrong patient');
      expect(
        db.addNoteAddendum(parentNoteId: 'n1', reason: 'late result'),
        throwsStateError,
      );
    });

    test('retracting with no reason', () async {
      await signedNote();
      expect(db.markNoteEnteredInError('n1', ''), throwsStateError);
    });

    test('cosigning an unsigned note', () async {
      await db.addClinicalEntry(draft());
      expect(db.cosignClinicalNote('n1'), throwsStateError);
    });
  });

  group('5. what an addendum actually does', () {
    late DatabaseService db;

    setUp(() {
      Get.reset();
      db = MockDatabaseService();
    });

    test('the parent survives it unchanged', () async {
      await db.addClinicalEntry(draft());
      final parent = await db.signClinicalNote('n1');

      await db.addNoteAddendum(
        parentNoteId: 'n1',
        reason: 'CT reported after signing',
      );

      final after = (await db.getClinicalEntriesStream('e1').first)
          .firstWhere((e) => e.id == 'n1');

      expect(after.status, equals(ClinicalNoteStatus.signed));
      expect(after.signedAt, equals(parent.signedAt));
      expect(after.genericNote?.content, equals('original text'),
          reason: 'the signed text is what was attested to');
      expect(after.isAddendum, isFalse);
    });

    test('the addendum is a draft of its own, awaiting its own signature',
        () async {
      await db.addClinicalEntry(draft());
      await db.signClinicalNote('n1');

      final child = await db.addNoteAddendum(
        parentNoteId: 'n1',
        reason: 'CT reported after signing',
      );

      expect(child.isAddendum, isTrue);
      expect(child.parentNoteId, equals('n1'));
      expect(child.addendumReason, equals('CT reported after signing'));
      expect(child.status, equals(ClinicalNoteStatus.draft),
          reason: 'an addendum is documentation; its author signs it when '
              'they are finished');
      expect(child.id, isNot(equals('n1')),
          reason: 'an addendum is its own row, not a rewrite of the parent');
      expect(child.encounterId, equals('e1'),
          reason: 'it belongs to the same encounter as the note it appends to');
      expect(child.patientId, equals('p1'));
    });

    test('a retraction keeps the note and its reason', () async {
      await db.addClinicalEntry(draft());
      await db.signClinicalNote('n1');
      final retracted =
          await db.markNoteEnteredInError('n1', 'documented on wrong patient');

      expect(retracted.status, equals(ClinicalNoteStatus.enteredInError));
      expect(retracted.errorReason, equals('documented on wrong patient'));
      expect(retracted.genericNote?.content, equals('original text'),
          reason: 'retracting a statement is part of the record; deleting it '
              'is not');
      expect(retracted.status.isRetracted, isTrue);
      expect(retracted.status.isEditable, isFalse);
    });
  });
}
