// Phase 4c of the clinical note composer (docs/clinical-note-composer-design.md),
// and the Phase 0 bug it uncovered.
//
// The bug is the more important half. 20260923200000 constrained the signature
// columns as an equality:
//
//   check ((status = 'signed') = (signed_at is not null and signed_by_id is not null))
//
// Retracting a signed note leaves the signature in place — correctly, since
// the record should go on showing who attested to what was later withdrawn —
// so the check read (false) = (true) and refused the update. Every signed note
// has been unretractable since Phase 0, which meant a note written on the
// wrong patient could not be taken back.
//
// It survived Phase 0's verification because that only exercised
// mark_note_entered_in_error far enough to watch it refuse a blank reason. A
// refusal firing is not the same as the success path working.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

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

String cosignMigration() => File(
      'supabase/migrations/20260923700000_clinical_note_cosign_queue.sql',
    ).readAsStringSync();

String fixMigration() => File(
      'supabase/migrations/20260923650000_fix_retracting_a_signed_note.sql',
    ).readAsStringSync();

/// The constraint definition actually in force — the last one added for that
/// name across all migrations.
String liveSignatureConstraint() {
  String? found;
  for (final file in sqlFiles()) {
    final source = file.readAsStringSync();
    final matches = RegExp(
      r'add constraint clinical_entries_signature_complete\s+check\s*\(([\s\S]*?)\n\s*\);',
    ).allMatches(source);
    for (final m in matches) {
      found = m.group(1);
    }
  }
  if (found == null) fail('No signature constraint found');
  return found;
}

String liveBodyOf(String functionName) {
  final signature = 'create or replace function public.$functionName(';
  for (final file in sqlFiles().reversed) {
    final source = file.readAsStringSync();
    final start = source.indexOf(signature);
    if (start < 0) continue;
    final end = source.indexOf('\n\$\$;', start);
    return end < 0 ? source.substring(start) : source.substring(start, end + 4);
  }
  fail('No definition of $functionName found');
}

/// The view body, for the queue assertions.
String cosignView() {
  final m = RegExp(
    r'create or replace view public\.clinical_notes_awaiting_cosign[\s\S]*?;',
  ).firstMatch(cosignMigration());
  if (m == null) fail('No clinical_notes_awaiting_cosign view found');
  return m.group(0)!;
}

void main() {
  group('1. a signed note can be retracted', () {
    test('the constraint is an implication, not an equality', () {
      final check = liveSignatureConstraint();

      // The equality is the bug: it forces a retracted note to give up its
      // signature, which it must not do and cannot do.
      expect(check.contains("(status = 'signed') = ("), isFalse,
          reason: 'an equality here makes every signed note unretractable');
      expect(check, contains('entered_in_error'),
          reason: 'a retracted note keeps whatever signature it had');
    });

    test('a draft still cannot carry a signature', () {
      final check = liveSignatureConstraint();
      expect(check, contains("status = 'draft'"));
      expect(check, contains('signed_at is null'),
          reason: 'a forged signature on a draft is the thing the original '
              'constraint was right to prevent');
    });

    test('the migration refuses to deploy if the equality returns', () {
      expect(fixMigration(), contains('is an equality again'));
    });

    test('retraction still keeps the note', () {
      // Unchanged by the fix, and worth re-pinning beside it.
      final body = liveBodyOf('mark_note_entered_in_error');
      expect(body.contains('delete from public.clinical_entries'), isFalse);
      expect(body, contains("status       = 'entered_in_error'"));
    });
  });

  group('2. only what needs a second signature is queued', () {
    test('the queue is driven by the note type, not by every signed note', () {
      final view = cosignView();

      expect(view, contains('t.requires_cosign'),
          reason: 'a queue that lists everything is a queue nobody reads');
      expect(view, contains("e.status = 'signed'"));
      expect(view, contains('e.cosigned_at is null'));
    });

    test('a retracted note is not waiting for anything', () {
      // status = 'signed' excludes it, which is the point — endorsing a
      // withdrawal is not a thing to invite somebody to do.
      expect(cosignView(), contains("e.status = 'signed'"));
    });

    test('the view reads as the caller', () {
      // Same mistake clinical_note_headers made: an owner-rights view would
      // list sensitive-typed notes to readers who cannot open them.
      expect(cosignMigration(), contains('security_invoker = true'));
      expect(cosignMigration(), contains('is not security_invoker'),
          reason: 'the migration should refuse to deploy without it');
    });
  });

  group('3. the people who can cosign are told', () {
    test('by permission, not by role', () {
      final body = liveBodyOf('sign_clinical_note');
      expect(body, contains("users_with_permission('cosign_clinical_note')"));
    });

    test('and never the person who just signed it', () {
      // notify_users() already excludes the acting user, which is the same
      // rule cosign_clinical_note() enforces when refusing a self-cosignature.
      expect(liveBodyOf('notify_users'), contains('p.id <> auth.uid()'));
    });

    test('a failed notification does not fail the signature', () {
      final body = liveBodyOf('sign_clinical_note');

      // The one place a swallowed error is right: the signature is the
      // clinical record, the notification is a convenience, and the queue
      // view finds the note either way.
      expect(body, contains('raise warning'));
      expect(body, contains('Cosign notification failed'));
    });

    test('the restated function kept every guard it was copied from', () {
      final body = liveBodyOf('sign_clinical_note');

      for (final guard in [
        "has_permission('sign_clinical_note')",
        'was already signed',
        'marked entered in error and cannot be signed',
        'a reviewer cosigns rather than signs',
        'signed_at    = now()',
      ]) {
        expect(body, contains(guard),
            reason: 'restating a function is where guards get dropped');
      }
      expect(cosignMigration(), contains('lost one of its guards'),
          reason: 'and the migration should check that for itself');
    });
  });

  group('4. the queue has an index that matches it', () {
    test('partial, on the columns it filters', () {
      expect(
          cosignMigration(), contains('clinical_entries_awaiting_cosign_idx'));
      expect(cosignMigration(),
          contains("where status = 'signed' and cosigned_at is null"));
    });
  });
}
