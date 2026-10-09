import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Two guards that only exist inside SECURITY DEFINER functions, where no
// policy will catch their absence.
//
// mci_rapid_intake writes public.patients and public.encounters as its owner,
// so patients_insert and encounters_insert -- the only things gating patient
// and encounter creation, both `with check (has_permission('create_encounter'))`
// from 20260904120000 -- are never consulted for its inserts. It carried no
// check of its own, so any authenticated user could create records through it.
// Every sibling RPC in the feature checked something; this one checked nothing.
//
// merge_mci_patient refused a source that had already been merged but never
// asked the same of the target, so a chart could be merged onto a tombstone
// the directory hides, with no unmerge to get it back.
//
// Neither is reachable from Dart and nothing in the suite runs SQL, so these
// read the migrations as text -- the approach sidebar_route_parity_test.dart
// and permission_catalogue_test.dart already take to cross-file invariants.

final Directory migrations = Directory('supabase/migrations');

List<File> sqlFiles() {
  final files = migrations
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.sql'))
      .toList();
  // Migration order is filename order, so the last file defining a function
  // holds the definition actually in force. listSync promises no order.
  files.sort((a, b) => a.path.compareTo(b.path));
  return files;
}

/// The last-applied definition of [functionName], from the point its signature
/// opens. Header comments sit above that and are deliberately excluded -- a
/// comment quoting the old code is not the code.
String liveDefinitionOf(String functionName) {
  final signature = 'create or replace function public.$functionName(';
  for (final file in sqlFiles().reversed) {
    final source = file.readAsStringSync();
    final start = source.indexOf(signature);
    if (start < 0) continue;
    return source.substring(start);
  }
  fail('No definition of $functionName found in supabase/migrations');
}

/// Everything up to the next function definition, so a check belonging to a
/// later function in the same file cannot be mistaken for this one's.
String liveBodyOf(String functionName) {
  final whole = liveDefinitionOf(functionName);
  final next = whole.indexOf('create or replace function public.', 1);
  return next < 0 ? whole : whole.substring(0, next);
}

void main() {
  group('who may register a casualty', () {
    test('rapid intake requires the permission its tables require', () {
      final body = liveBodyOf('mci_rapid_intake');

      expect(
        body.contains("has_permission('create_encounter')"),
        isTrue,
        reason: 'security definer bypasses patients_insert and '
            'encounters_insert, which both require create_encounter',
      );
    });

    test('the refusal is loud, and names the permission', () {
      final body = liveBodyOf('mci_rapid_intake');

      expect(body.contains("errcode = '42501'"), isTrue);
      expect(
        body.contains('create_encounter permission'),
        isTrue,
        reason: 'an administrator should be able to fix the role from the '
            'message rather than guess mid-incident',
      );
    });

    test('the check runs before anything is written', () {
      final body = liveBodyOf('mci_rapid_intake');

      final check = body.indexOf("has_permission('create_encounter')");
      // The patient is created by register_unidentified_patient since
      // 20261226100000, which asks for the same permission itself.
      final firstWrite = body.indexOf('public.register_unidentified_patient(');
      final counterBump = body.indexOf('casualty_seq = casualty_seq + 1');

      expect(check, greaterThan(-1));
      expect(firstWrite, greaterThan(-1));
      expect(check, lessThan(firstWrite),
          reason: 'no patient row before the caller is allowed one');
      expect(check, lessThan(counterBump),
          reason: 'a refused call must not consume a casualty number');
    });
  });

  group('what a merge will not merge onto', () {
    test('a target that has itself been merged is refused', () {
      final body = liveBodyOf('merge_patients');

      expect(
        RegExp(r'if\s+v_target\.is_merged\s+then').hasMatch(body),
        isTrue,
        reason: 'merging onto a tombstone hides the whole chart, and there '
            'is no unmerge',
      );
    });

    test('the source is still refused too', () {
      final body = liveBodyOf('merge_patients');

      expect(
        RegExp(r'if\s+v_source\.is_merged\s+then').hasMatch(body),
        isTrue,
      );
    });

    test('both checks run before any row is repointed', () {
      final body = liveBodyOf('merge_patients');

      final targetCheck = body.indexOf('v_target.is_merged');
      final firstRepoint = body.indexOf('update public.encounters');

      expect(targetCheck, greaterThan(-1));
      expect(
        targetCheck,
        lessThan(firstRepoint),
        reason: 'a refused merge must move nothing at all',
      );
    });

    test('the refusal names the surviving record', () {
      final body = liveBodyOf('merge_patients');

      // Following merged_into_id automatically would redirect an irreversible
      // operation to a patient the operator did not choose. Naming it lets
      // them re-run deliberately.
      expect(body.contains('v_target.merged_into_id'), isTrue);
    });
  });
}
