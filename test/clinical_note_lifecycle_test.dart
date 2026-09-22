// Phase 0 of the clinical note composer (docs/clinical-note-composer-design.md).
//
// Two properties are load-bearing and neither is reachable from Dart:
//
//   1. No client UPDATE can move a note into 'signed'. Signing happens inside
//      sign_clinical_note() or it does not happen. If the `with check` on
//      clinical_entries_update is ever relaxed, a client can sign a note by
//      writing a column, and every signature in the system becomes a claim
//      rather than a record.
//
//   2. A signed note's content does not change. RLS alone cannot promise that:
//      every security definer function in this schema writes clinical tables as
//      their owner and bypasses policies entirely, so the guarantee lives in a
//      trigger.
//
// Nothing in this suite runs SQL, so these read the migrations as text — the
// approach mhpss_seal_policy_test.dart, permission_catalogue_test.dart and
// mci_rpc_guards_test.dart already take to cross-file invariants.
//
// If one of these fails, do not relax the assertion. The assertion is the
// feature.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';

final Directory migrations = Directory('supabase/migrations');

List<File> sqlFiles() {
  final files = migrations
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.sql'))
      .toList();
  // Migration order is filename order, so the last file defining something
  // holds what is actually in force. listSync promises no order.
  files.sort((a, b) => a.path.compareTo(b.path));
  return files;
}

String allMigrationSql() =>
    sqlFiles().map((f) => f.readAsStringSync()).join('\n');

String lifecycleMigration() => File(
      'supabase/migrations/20260923200000_clinical_note_lifecycle.sql',
    ).readAsStringSync();

/// The last-applied definition of [functionName], from its signature onward.
/// Header comments sit above that and are excluded: a comment quoting the old
/// code is not the code.
String liveBodyOf(String functionName) {
  final signature = 'create or replace function public.$functionName(';
  for (final file in sqlFiles().reversed) {
    final source = file.readAsStringSync();
    final start = source.indexOf(signature);
    if (start < 0) continue;
    final whole = source.substring(start);
    final next = whole.indexOf('create or replace function public.', 1);
    return next < 0 ? whole : whole.substring(0, next);
  }
  fail('No definition of $functionName found in supabase/migrations');
}

/// The last-applied `create policy` statement named [policyName].
String livePolicy(String policyName) {
  final pattern = RegExp(
    r'create policy\s+' + policyName + r'\s+on\s+public\.\w+\s+(.*?);',
    dotAll: true,
    caseSensitive: false,
  );
  String? found;
  for (final file in sqlFiles()) {
    for (final m in pattern.allMatches(file.readAsStringSync())) {
      found = m.group(0);
    }
  }
  if (found == null) fail('No policy $policyName found in supabase/migrations');
  return found;
}

void main() {
  test('the migrations are where this test thinks they are', () {
    expect(migrations.existsSync(), isTrue);
    expect(lifecycleMigration(), contains('clinical_entries'),
        reason: 'the lifecycle migration has moved or been renamed');
  });

  group('1. a client cannot sign a note by writing a column', () {
    test('the update policy refuses anything that is not a draft', () {
      final policy = livePolicy('clinical_entries_update');

      expect(policy, contains("with check (status = 'draft')"),
          reason: 'without this an UPDATE can set status to signed directly, '
              'and sign_clinical_note becomes decorative');
      expect(policy.contains("status = 'draft'"), isTrue,
          reason: 'the using clause must exclude signed rows too, or a signed '
              'note is editable right up until the with-check fires');
    });

    test('the update policy is scoped to the author', () {
      final policy = livePolicy('clinical_entries_update');

      expect(policy, contains('author_profile_id'),
          reason: 'the policy this replaced let any doctor or nurse rewrite '
              "any clinician's note");
      expect(policy, contains('auth.uid()'));
    });

    test('a signed note cannot be deleted', () {
      final policy = livePolicy('clinical_entries_delete');

      expect(policy, contains("status = 'draft'"),
          reason: 'entered_in_error is how a signed note is retracted; '
              'deletion would remove the retraction as well as the note');
    });
  });

  group('2. a signed note does not change', () {
    test('the guard trigger is attached before update', () {
      final sql = allMigrationSql();

      expect(sql, contains('create trigger clinical_entries_guard_write'));
      expect(
        RegExp(r'clinical_entries_guard_write\s+before update on public\.clinical_entries',
                dotAll: true)
            .hasMatch(sql),
        isTrue,
        reason: 'an after-update trigger cannot refuse the write it observes',
      );
    });

    test('the guard refuses content changes once a note leaves draft', () {
      final body = liveBodyOf('guard_clinical_entry_write');

      expect(body, contains("old.status <> 'draft'"));
      expect(body, contains('new.payload'),
          reason: 'payload is where the entire note body lives');
      expect(body, contains('raise exception'));
    });

    test('lifecycle columns are refused at every status, draft included', () {
      final body = liveBodyOf('guard_clinical_entry_write');

      // Forging signed_by on a draft and signing it afterwards would leave a
      // note attributed to somebody who never saw it.
      for (final column in [
        'new.status',
        'new.author_profile_id',
        'new.signed_by_id',
        'new.signed_at',
        'new.cosigned_by_id',
        'new.error_reason',
      ]) {
        expect(body, contains(column),
            reason: '$column is writable by any client UPDATE without a guard');
      }

      final draftOnlyCheck = body.indexOf("old.status <> 'draft'");
      final lifecycleCheck = body.indexOf('new.signed_by_id');
      expect(lifecycleCheck, greaterThan(-1));
      expect(
        lifecycleCheck,
        lessThan(draftOnlyCheck),
        reason: 'the signature columns must be guarded before, and '
            'independently of, the draft-only content check — otherwise they '
            'are unguarded on a draft',
      );
    });

    test('an MCI merge can still move a signed note', () {
      final body = liveBodyOf('guard_clinical_entry_write');

      // merge_mci_patient repoints patient_id on charts that hold signed
      // notes. Refusing that would break post-MCI reconciliation, which is
      // irreversible and happens under time pressure.
      expect(body.contains('new.patient_id'), isFalse,
          reason: 'guarding patient_id would make merge_mci_patient raise on '
              'any chart containing a signed note');
      expect(body.contains('new.encounter_id'), isFalse);
    });

    test('the merge still repoints clinical entries', () {
      // Belt and braces on the above: if the merge ever stops touching
      // clinical_entries, notes are orphaned on a tombstone instead.
      expect(liveBodyOf('merge_mci_patient'),
          contains('update public.clinical_entries'));
    });
  });

  group('3. the signature is the server\'s, not the device\'s', () {
    test('sign stamps its own time and actor', () {
      final body = liveBodyOf('sign_clinical_note');

      expect(body, contains('signed_at    = now()'),
          reason: 'a tablet with a wrong clock would reorder two signatures');
      expect(body, contains('signed_by_id = auth.uid()'));
    });

    test('no transition takes a time or an actor from the caller', () {
      for (final fn in [
        'sign_clinical_note',
        'cosign_clinical_note',
        'mark_note_entered_in_error',
      ]) {
        final signature = liveBodyOf(fn).split(')').first;
        expect(signature.contains('timestamptz'), isFalse,
            reason: '$fn accepts a client-supplied time');
        expect(signature.contains('p_user'), isFalse,
            reason: '$fn accepts a client-supplied actor');
      }
    });

    test('each transition checks a permission before it writes', () {
      for (final entry in {
        'sign_clinical_note': 'sign_clinical_note',
        'cosign_clinical_note': 'cosign_clinical_note',
        'mark_note_entered_in_error': 'amend_clinical_note',
      }.entries) {
        final body = liveBodyOf(entry.key);
        final check = body.indexOf("has_permission('${entry.value}')");
        final write = body.indexOf('update public.clinical_entries');

        expect(check, greaterThan(-1),
            reason: '${entry.key} gates on nothing');
        expect(check, lessThan(write),
            reason: '${entry.key} writes before it checks');
      }
    });
  });

  group('4. the transitions refuse what they should', () {
    test('a note cannot be signed twice', () {
      final body = liveBodyOf('sign_clinical_note');
      expect(body, contains("v_note.status = 'signed'"));
      expect(body, contains('already signed'));
    });

    test('a reviewer cosigns rather than signs somebody else\'s note', () {
      final body = liveBodyOf('sign_clinical_note');
      expect(body, contains('v_note.author_profile_id is distinct from auth.uid()'));
    });

    test('one person cannot be both signer and cosigner', () {
      final body = liveBodyOf('cosign_clinical_note');
      expect(body, contains('v_note.signed_by_id = auth.uid()'),
          reason: 'a cosignature is a second pair of eyes or it is nothing');
      expect(body, contains("v_note.status <> 'signed'"),
          reason: 'cosigning an unsigned note endorses something still being '
              'written');
    });

    test('a retraction carries a reason and keeps the note', () {
      final body = liveBodyOf('mark_note_entered_in_error');

      expect(body, contains("btrim(p_reason) = ''"),
          reason: 'a retraction with no reason is not a record of anything');
      expect(body.contains('delete from public.clinical_entries'), isFalse,
          reason: 'retracting a statement is part of the record; deleting it '
              'is not');
      expect(body, contains("status       = 'entered_in_error'"));
    });
  });

  group('5. an insert cannot arrive pre-signed', () {
    test('the stamp trigger forces a new note into draft', () {
      final body = liveBodyOf('stamp_clinical_entry_author');

      expect(body, contains("new.status         := 'draft'"),
          reason: 'a signature is an act recorded when it happens, not a '
              'field a client can post');
      expect(body, contains('new.signed_at      := null'));
      expect(body, contains('new.author_profile_id := auth.uid()'),
          reason: 'the client no longer says who wrote a note');
    });
  });

  group('6. the new permissions can actually be granted', () {
    test('each is in the catalogue the roles screen renders', () {
      final catalogue = {for (final p in AppPermissions.all) p.code};

      for (final code in [
        AppPermissions.signClinicalNote,
        AppPermissions.cosignClinicalNote,
        AppPermissions.amendClinicalNote,
      ]) {
        expect(catalogue, contains(code),
            reason: 'the server enforces $code and no administrator could '
                'grant it');
      }
    });

    test('the seeded clinical roles are given signing', () {
      final sql = lifecycleMigration();

      expect(sql, contains("unnest(permissions || array['sign_clinical_note'])"));
      // Nurses sign nursing notes. Omitting them would leave every nursing
      // note permanently a draft.
      expect(
        RegExp(r"array\['sign_clinical_note'\][\s\S]{0,200}?where id in \(([^)]*)\)")
            .firstMatch(sql)
            ?.group(1),
        contains("'nurse'"),
      );
    });
  });
}
