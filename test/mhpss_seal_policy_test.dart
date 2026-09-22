// The highest-value test in this codebase, and the cheapest.
//
// Everything else here can be fixed in a later commit. A counselling
// narrative that has already been read by somebody it was sealed against
// cannot be un-read, and a patient who was told their disclosure was
// confidential cannot be un-told.
//
// So this reads the migrations as text and asserts the four properties the
// seal rests on, rather than trusting that nobody will absent-mindedly undo
// one of them. It is modelled on permission_catalogue_test.dart, which found
// a real gap the same way.
//
// If one of these fails, do not relax the assertion. The assertion is the
// feature.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';

final Directory migrations = Directory('supabase/migrations');

String allMigrationSql() {
  final files = migrations
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.sql'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  return files.map((f) => f.readAsStringSync()).join('\n');
}

String sealMigration() => File(
      'supabase/migrations/20260922400000_mhpss_sealed_note.sql',
    ).readAsStringSync();

/// Policy statements naming [table], across every migration.
List<String> policiesOn(String table) {
  final pattern = RegExp(
    r'create policy\s+(\w+)\s+on\s+public\.' + table + r'\s+(.*?);',
    dotAll: true,
    caseSensitive: false,
  );
  return pattern.allMatches(allMigrationSql()).map((m) => m.group(0)!).toList();
}

void main() {
  test('the migrations are where this test thinks they are', () {
    expect(migrations.existsSync(), isTrue);
    expect(sealMigration(), contains('mhpss_session_notes'),
        reason: 'the seal migration has moved or been renamed');
  });

  group('1. admin cannot read through the seal', () {
    test('every policy on the notes uses the strict check', () {
      // has_permission() short-circuits role 'admin' to true. That is correct
      // for every operational permission in this system and wrong for
      // exactly this one: administering a hospital is not counselling in it.
      final policies = policiesOn('mhpss_session_notes');
      expect(policies, isNotEmpty,
          reason: 'if this is empty the regex stopped matching, not the '
              'policies stopped existing');

      for (final p in policies) {
        expect(p, contains('has_permission_strict'),
            reason: 'a policy on the sealed note does not use the strict '
                'check:\n$p');
        expect(
          RegExp(r'(?<!_)\bhas_permission\(').hasMatch(p),
          isFalse,
          reason: 'a policy on the sealed note uses has_permission(), which '
              'lets every admin read every counselling narrative:\n$p',
        );
      }
    });

    test('the strict function itself has no admin branch', () {
      final fn = RegExp(
        r'create or replace function public\.has_permission_strict.*?\$\$;',
        dotAll: true,
      ).firstMatch(allMigrationSql());
      expect(fn, isNotNull);
      expect(fn!.group(0), isNot(contains("'admin'")),
          reason: 'an admin short-circuit was added to the one function that '
              'exists to not have one');
    });

    test('the mock admin does not hold it either', () {
      // The mock's admin is AppPermissions.all minus this one. A mock that
      // granted it would let a widget test watch an administrator read a
      // counselling narrative and record that as a pass — the suite would go
      // green on the exact behaviour the database exists to prevent.
      final admin = MockAuthService.mockRoles
          .firstWhere((r) => r.id == AppRoles.admin);
      // The LIST, not hasPermission(): that method carries the same admin
      // short-circuit the seal exists to escape, which is why the chart asks
      // AuthController.canStrict() instead.
      expect(admin.permissions, isNot(contains(AppPermissions.readMhpssNote)));
      // And it really is otherwise complete, so this is a deliberate
      // exclusion rather than a thin fixture.
      expect(admin.permissions, contains(AppPermissions.recordMhpssSession));
      expect(admin.permissions, contains(AppPermissions.manageUsers));
    });

    test('exactly one seeded role holds the seal', () {
      final holders = MockAuthService.mockRoles
          .where((r) => r.permissions.contains(AppPermissions.readMhpssNote))
          .map((r) => r.id)
          .toList();
      expect(holders, ['mhpssCounsellor']);
    });

    test('the seeded admin role is not granted the permission', () {
      final roles = File(
        'supabase/migrations/20260922110000_therapy_roles.sql',
      ).readAsStringSync();
      // The migration asserts this itself and refuses to apply otherwise;
      // this catches the assertion being removed.
      expect(roles, contains("raise exception"));
      expect(roles, contains('admin holds read_mhpss_note'));
    });
  });

  group('2. the narrative never enters the realtime stream', () {
    test('mhpss_session_notes is in no publication statement', () {
      // Every other table added since 20260915500000 joins supabase_realtime.
      // This one must not: a sealed narrative has one live reader, and the
      // WAL is a second copy nobody needs.
      final adds = RegExp(
        r'alter publication supabase_realtime add table(.*?);',
        dotAll: true,
        caseSensitive: false,
      ).allMatches(allMigrationSql());

      for (final m in adds) {
        expect(m.group(1), isNot(contains('mhpss_session_notes')),
            reason: 'the sealed note was added to the realtime publication');
      }
    });

    test('the open layer IS published, so this is not a blanket omission', () {
      final sql = allMigrationSql();
      expect(sql, contains('public.mhpss_episodes, public.mhpss_sessions'),
          reason: 'if the open tables stopped being published, the test '
              'above would pass for the wrong reason');
    });
  });

  group('3. a narrative can be amended but never erased', () {
    test('there is no delete policy on the notes', () {
      for (final p in policiesOn('mhpss_session_notes')) {
        expect(p.toLowerCase(), isNot(contains('for delete')),
            reason: 'delete_records must not reach a counselling note; an '
                'erroneous note is amended, which keeps edit_history');
      }
    });

    test('the contact FK restricts rather than cascades', () {
      // on delete cascade would mean deleting an open contact row silently
      // destroys the narrative attached to it.
      expect(sealMigration(), contains('on delete restrict'));
      expect(
        RegExp(r'references public\.mhpss_sessions \(id\) on delete cascade')
            .hasMatch(sealMigration()),
        isFalse,
      );
    });

    test('only the author may amend', () {
      final update = policiesOn('mhpss_session_notes')
          .firstWhere((p) => p.toLowerCase().contains('for update'));
      expect(update, contains('author_id = auth.uid()'),
          reason: 'a supervisor who disagrees writes their own note; they do '
              'not edit somebody else’s account of a conversation they '
              'were not in');
    });
  });

  group('4. the owner cannot bypass, and the danger still crosses', () {
    test('row level security is forced, not merely enabled', () {
      // merge_mci_patient runs security definer as the table owner. Without
      // force, the owner bypasses every policy above.
      expect(sealMigration(),
          contains('alter table public.mhpss_session_notes force row level security'));
    });

    test('a note cannot be written before the risk question is answered', () {
      final trigger = RegExp(
        r'create or replace function public\.mhpss_note_requires_risk.*?\$\$;',
        dotAll: true,
      ).firstMatch(sealMigration());
      expect(trigger, isNotNull);
      expect(trigger!.group(0), contains("'notAssessed'"),
          reason: 'the only mechanism keeping the two layers honest is that '
              'you cannot record what was said without having recorded, in '
              'the open, whether this person is safe');
      expect(trigger.group(0), contains('has_sealed_note'),
          reason: 'the same trigger raises the flag the chart shows a lock '
              'for');
    });

    test('the merge leaves the narrative alone by construction', () {
      final merge = File(
        'supabase/migrations/20260922500000_merge_includes_therapies.sql',
      ).readAsStringSync();
      expect(merge, contains('update public.mhpss_sessions set patient_id'));
      expect(
        RegExp(r'update public\.mhpss_session_notes set patient_id')
            .hasMatch(merge),
        isFalse,
        reason: 'the note carries no patient_id, so a merge cannot half-move '
            'it — that is the point of the denormalisation this schema did '
            'not do',
      );
    });
  });

  group('5. no narrative leaks into an export', () {
    test('the document builders never reference the sealed table or model',
        () {
      for (final path in const [
        'lib/ui/features/patient/widgets/generate_document_dialog.dart',
        'lib/ui/features/patient/widgets/printable_disposition_dialog.dart',
      ]) {
        final src = File(path).readAsStringSync();
        expect(src.toLowerCase(), isNot(contains('mhpss_session_note')));
        expect(src, isNot(contains('MhpssSessionNote')));
        expect(src, isNot(contains('readMhpssNote')));
      }
    });

    test('nothing outside the tab and the data layer reads a narrative', () {
      // There is no bulk path to these rows on purpose. If a report, an
      // export or a portal starts calling readMhpssNote, that is a decision
      // somebody should have to make on purpose.
      final callers = <String>[];
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        final src = f.readAsStringSync();
        // A call, not a mention: app_permissions.dart declares a constant
        // of the same name, and naming the permission is not reading a note.
        if (RegExp(r'readMhpssNote(?:ForContact)?\s*\(').hasMatch(src)) {
          callers.add(f.path);
        }
      }

      const allowed = {
        'lib/data/services/database_service.dart',
        'lib/data/services/supabase_database_service.dart',
        'lib/data/services/service_provider.dart',
        'lib/data/repositories/patient_repository.dart',
        'lib/ui/features/patient/widgets/pathways/mhpss_pathway_tab.dart',
      };

      final unexpected =
          callers.where((c) => !allowed.contains(c)).toList()..sort();
      expect(unexpected, isEmpty,
          reason: 'a new caller reached a sealed narrative:\n'
              '${unexpected.join('\n')}');
    });
  });
}
