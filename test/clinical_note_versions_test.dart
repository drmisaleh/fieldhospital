// Phase 1a of the clinical note composer (docs/clinical-note-composer-design.md).
//
// The property under test is that a note's version history is written by the
// database and cannot be written by anything else. Phase 0 stopped a clinician
// rewriting somebody else's note; this stops a client deciding what the record
// of its own edits says.
//
// Two halves, tested two ways. The SQL invariants read the migrations as text,
// the way mhpss_seal_policy_test.dart and clinical_note_lifecycle_test.dart do.
// The Dart half runs against the in-memory DatabaseService, which stands in for
// the trigger.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_note_version.dart';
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

String allMigrationSql() =>
    sqlFiles().map((f) => f.readAsStringSync()).join('\n');

String versionsMigration() => File(
      'supabase/migrations/20260923300000_clinical_note_versions.sql',
    ).readAsStringSync();

/// The last-applied definition of [functionName], ending at the `$$;` that
/// closes its body.
///
/// mci_rpc_guards_test.dart cuts at the next function instead, which is fine
/// when one follows. It is not fine for the last function in a file: the body
/// then runs on into whatever comes after — and the assertion block of
/// 20260923300000 names `edit_history` on purpose, to check that no function
/// still does.
String liveBodyOf(String functionName) {
  final signature = 'create or replace function public.$functionName(';
  for (final file in sqlFiles().reversed) {
    final source = file.readAsStringSync();
    final start = source.indexOf(signature);
    if (start < 0) continue;
    final end = source.indexOf('\n\$\$;', start);
    return end < 0
        ? source.substring(start)
        : source.substring(start, end + 4);
  }
  fail('No definition of $functionName found in supabase/migrations');
}

/// Every function name defined anywhere in the migrations.
Set<String> allFunctionNames() {
  final names = <String>{};
  for (final file in sqlFiles()) {
    for (final m in RegExp(r'create or replace function public\.(\w+)\(')
        .allMatches(file.readAsStringSync())) {
      names.add(m.group(1)!);
    }
  }
  return names;
}

ClinicalEntry note({String id = 'n1', String complaint = 'first'}) =>
    ClinicalEntry(
      id: id,
      encounterId: 'e1',
      patientId: 'p1',
      type: ClinicalEntryType.genericNote,
      authorId: 'u1',
      authorName: 'Dr A',
      authorRole: 'doctor',
      createdAt: DateTime(2026, 9, 22, 9),
      genericNote: GenericNoteData(title: 'Note', content: complaint),
    );

void main() {
  test('the migrations are where this test thinks they are', () {
    expect(migrations.existsSync(), isTrue);
    expect(versionsMigration(), contains('clinical_note_versions'));
  });

  group('1. a client cannot write a version', () {
    test('the table has no insert, update or delete policy', () {
      // The trigger is security definer and writes as the table owner, so it
      // needs no policy. Anything reachable from PostgREST does.
      final policies = RegExp(
        r'create policy\s+(\w+)\s+on\s+public\.clinical_note_versions\s+for\s+(\w+)',
        caseSensitive: false,
      ).allMatches(allMigrationSql());

      expect(policies, isNotEmpty,
          reason: 'if this is empty the regex stopped matching, not the '
              'policies stopped existing');
      for (final p in policies) {
        expect(p.group(2)!.toLowerCase(), equals('select'),
            reason: 'a ${p.group(2)} policy on the version trail would let a '
                'client forge one: ${p.group(0)}');
      }
    });

    test('the migration asserts that for itself', () {
      expect(versionsMigration(), contains('could forge a version'),
          reason: 'the migration should refuse to deploy if a write policy '
              'is ever added');
    });

    test('nothing in Dart sends a version to the database', () {
      final lib = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));

      for (final file in lib) {
        final source = file.readAsStringSync();
        expect(source.contains("from('clinical_note_versions')\n") &&
            RegExp(r"from\('clinical_note_versions'\)[\s\S]{0,120}?\.(insert|update|upsert|delete)\(")
                .hasMatch(source),
            isFalse,
            reason: '${file.path} writes to the version trail');
      }
    });

    test('editHistory is gone from the model and both services', () {
      for (final path in [
        'lib/data/models/clinical_entry.dart',
        'lib/data/services/database_service.dart',
        'lib/data/services/supabase_database_service.dart',
      ]) {
        final source = File(path).readAsStringSync();
        // Prose may still name it; a field access or assignment may not.
        expect(RegExp(r'editHistory\s*[:.\[]').hasMatch(source), isFalse,
            reason: '$path still handles a client-side edit history');
      }
    });
  });

  group('2. not every write is a version', () {
    test('identity repointing makes none', () {
      final body = liveBodyOf('snapshot_clinical_entry_version');

      // merge_mci_patient sets patient_id on every note of a merged chart.
      // Versioning those would bury the documentation in merge noise.
      expect(body, contains('return null'));
      expect(body.contains('new.patient_id'), isFalse,
          reason: 'patient_id is not content and must not trigger a version');
      expect(
          RegExp(r'new\.payload\s+is distinct from old\.payload').hasMatch(body),
          isTrue,
          reason: 'a payload change is what makes a version');
    });

    test('the trail is keyed by note, so a merge needs no change', () {
      final create = RegExp(
        r'create table if not exists public\.clinical_note_versions\s*\((.*?)\n\);',
        dotAll: true,
      ).firstMatch(versionsMigration());

      expect(create, isNotNull);
      expect(create!.group(1), contains('note_id'));
      expect(create.group(1)!.contains('patient_id'), isFalse,
          reason: 'a denormalised patient_id would oblige merge_mci_patient '
              'to repoint this table, and a clinical table missing from the '
              'merge is how notes are orphaned on a tombstone');
    });

    test('a signed note gets a version, because that is what was signed', () {
      final body = liveBodyOf('snapshot_clinical_entry_version');
      expect(body, contains("when 'signed'           then 'signed'"));
    });

    test('audit rows are not written twice', () {
      // The Phase 0 transitions write their own, with the retraction reason.
      final body = liveBodyOf('snapshot_clinical_entry_version');
      expect(body, contains("if v_change in ('created', 'edited') then"),
          reason: 'signed/cosigned/entered_in_error are already audited by '
              'their RPCs; auditing them here would double every row');
    });
  });

  group('3. dropping the column did not strand the Phase 0 guard', () {
    // guard_clinical_entry_write() listed new.edit_history among the content
    // columns it refuses to see changed on a signed note. plpgsql resolves
    // record fields at run time, so dropping the column compiled fine and
    // then failed every later UPDATE of a non-draft note -- including
    // merge_mci_patient repointing a signed note, which Phase 0 went out of
    // its way to keep working. Found by applying the migration to a scratch
    // database and exercising a merge; it would not have shown up in Dart.
    test('no live server function names the dropped column', () {
      final names = allFunctionNames();
      expect(names, isNotEmpty,
          reason: 'if this is empty the regex stopped matching');

      for (final name in names) {
        expect(liveBodyOf(name).contains('edit_history'), isFalse,
            reason: '$name still references edit_history, dropped by '
                '20260923300000; it will raise at run time on whichever '
                'write reaches that branch first');
      }
    });

    test('the guard was restated, not left behind', () {
      final body = liveBodyOf('guard_clinical_entry_write');

      expect(body.contains('edit_history'), isFalse);
      // The rest of the guard must survive the restatement intact.
      expect(body, contains("old.status <> 'draft'"));
      expect(body, contains('new.signed_by_id'));
      expect(body, contains('new.payload'));
      expect(body.contains('new.patient_id'), isFalse,
          reason: 'a merge must still be able to move a signed note');
    });

    test('the migration refuses to deploy if one is missed', () {
      expect(versionsMigration(),
          contains('still references edit_history, which no longer exists'));
    });
  });

  group('4. the backfill loses nothing', () {
    test('every note ends with at least one version', () {
      expect(versionsMigration(),
          contains('the backfill is incomplete'),
          reason: 'the migration must refuse to deploy if a note was missed');
    });

    test('the legacy payload is unwrapped by its own type key', () {
      // Each edit_history element is a whole ClinicalEntry.toMap(), whose
      // payload sits under a key equal to the type name.
      expect(versionsMigration(),
          contains("h.elem -> (h.elem->>'type')"));
    });

    test('edit_history is dropped, not left behind', () {
      expect(versionsMigration(),
          contains('drop column if exists edit_history'));
      expect(versionsMigration(), contains('edit_history survived the migration'));
    });
  });

  group('5. the Dart side reads a trail it did not write', () {
    late DatabaseService db;

    setUp(() => db = MockDatabaseService());

    test('a fresh note reports one version, its current state', () async {
      final entry = note();
      await db.addClinicalEntry(entry);

      final versions = await db.getClinicalNoteVersions(entry);

      expect(versions, hasLength(1));
      expect(versions.single.versionNumber, equals(1));
      expect(versions.single.snapshot.genericNote?.content, equals('first'));
    });

    test('an edit records the state it replaced, not the one it wrote',
        () async {
      final entry = note();
      await db.addClinicalEntry(entry);
      await db.updateClinicalEntry(note(complaint: 'second'));

      final versions = await db.getClinicalNoteVersions(note(complaint: 'second'));

      expect(versions, hasLength(2));
      expect(versions.first.snapshot.genericNote?.content, equals('first'),
          reason: 'the superseded text is what a history is for');
      expect(versions.last.snapshot.genericNote?.content, equals('second'));
      expect(versions.map((v) => v.versionNumber), equals([1, 2]),
          reason: 'versions are numbered in order, oldest first');
    });

    test('an unknown change_type reads as imported rather than throwing', () {
      // A row written by a future migration must not crash an older client.
      expect(ClinicalNoteChangeType.fromString('something_new'),
          equals(ClinicalNoteChangeType.imported));
      expect(ClinicalNoteChangeType.fromString(null),
          equals(ClinicalNoteChangeType.imported));
      expect(ClinicalNoteChangeType.fromString('entered_in_error'),
          equals(ClinicalNoteChangeType.enteredInError));
    });
  });

  group('6. a version rebuilds into a renderable note', () {
    test('the payload comes back under the key its type names', () {
      final parent = note();
      final rebuilt = ClinicalEntry.fromTypedPayload(
        type: ClinicalEntryType.genericNote,
        payload: const {'title': 'Old title', 'content': 'Old content'},
        identity: parent,
        version: 3,
        occurredAt: DateTime(2026, 9, 21, 8),
      );

      expect(rebuilt.genericNote?.content, equals('Old content'));
      expect(rebuilt.version, equals(3));
      expect(rebuilt.encounterId, equals(parent.encounterId),
          reason: 'a version row carries no encounter; it comes from the note');
      expect(rebuilt.createdAt, equals(DateTime(2026, 9, 21, 8)));
    });

    test('a payload of the wrong shape yields an empty note, not a crash', () {
      final rebuilt = ClinicalEntry.fromTypedPayload(
        type: ClinicalEntryType.genericNote,
        payload: null,
        identity: note(),
        version: 1,
        occurredAt: DateTime(2026, 9, 21, 8),
      );

      expect(rebuilt.genericNote, isNull);
      expect(rebuilt.id, equals('n1'));
    });
  });
}
