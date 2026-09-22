// Phase 1b of the clinical note composer (docs/clinical-note-composer-design.md).
//
// Making the note type a table a facility can extend creates two ways to be
// quietly wrong, and both are about a note claiming to be something it is not:
//
//   1. A type this build has no payload class for must not be relabelled as
//      one it does. The fallback used to be initialAssessment.
//
//   2. A type marked confidential must be unreadable without the permission —
//      through the note, and through its version trail, which holds the same
//      payload.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';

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

String typesMigration() => File(
      'supabase/migrations/20260923400000_clinical_note_types.sql',
    ).readAsStringSync();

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
    expect(typesMigration(), contains('clinical_note_types'));
  });

  group('1. an unknown type is not relabelled as a known one', () {
    test('it falls back to the generic shape', () {
      // A facility adds a code after this build shipped. The note has a title
      // and a narrative and nothing else this app can render — so that is
      // what it must be shown as.
      expect(ClinicalEntryType.fromString('dischargeSummary'),
          equals(ClinicalEntryType.genericNote));
      expect(ClinicalEntryType.fromString('somethingNobodyShipped'),
          equals(ClinicalEntryType.genericNote));
    });

    test('never to initialAssessment, which is a clinical claim', () {
      for (final unknown in [
        'operativeNote',
        'transferNote',
        'procedureNote',
        '',
        'x',
      ]) {
        expect(ClinicalEntryType.fromString(unknown),
            isNot(equals(ClinicalEntryType.initialAssessment)),
            reason: '"$unknown" would be presented as an initial assessment');
      }
    });

    test('the eight built-in codes still resolve to themselves', () {
      for (final type in ClinicalEntryType.values) {
        expect(ClinicalEntryType.fromString(type.name), equals(type),
            reason: '${type.name} must round-trip; it is the stored value');
      }
    });

    test('every seeded active code has a payload class', () {
      // A code seeded active is one the picker will offer. If the app has no
      // class for it, the note is authored into the generic shape and the
      // catalogue is lying about what it can capture.
      final active = RegExp(
        r"\('(\w+)',\s*'[^']*',\s*'[^']*',\s*'\w+',\s*\d+\)",
      ).allMatches(typesMigration()).map((m) => m.group(1)!).toSet();

      expect(active, hasLength(8),
          reason: 'the in-use seed block should hold exactly the eight codes '
              'that have payload classes');
      for (final code in active) {
        expect(ClinicalEntryType.values.map((e) => e.name), contains(code));
      }
    });

    test('the further types are seeded inactive', () {
      expect(typesMigration(), contains("'dischargeSummary'"));
      final block = typesMigration()
          .split('Further types from')
          .last
          .split('alter table')
          .first;
      expect(block, contains('false'),
          reason: 'a facility turns on what it uses; shipping fourteen live '
              'pickers on day one is not a feature');
    });
  });

  group('2. a confidential type is gated, and so is its trail', () {
    test('the note policy uses the strict check', () {
      final policy = livePolicy('clinical_entries_select');

      expect(policy, contains('has_permission_strict'),
          reason: 'has_permission() short-circuits role admin to true, which '
              'is wrong for a confidential narrative');
      expect(policy, contains('is_sensitive'));
    });

    test('the version trail is gated the same way', () {
      // The trail holds the same payload. Gating the note and not its history
      // would be a door with no lock beside a door with one.
      final policy = livePolicy('clinical_note_versions_select');

      expect(policy, contains('has_permission_strict'));
      expect(policy, contains('is_sensitive'));
    });

    test('the migration refuses to deploy if either gate is lost', () {
      expect(typesMigration(), contains('lost its sensitive-type gate'));
      expect(typesMigration(),
          contains('a way around the sensitive-type gate'));
    });

    test('the permission is grantable and granted to nobody', () {
      expect({for (final p in AppPermissions.all) p.code},
          contains(AppPermissions.readSensitiveNote));

      // Nothing is sensitive yet, so nothing should hold the key either.
      expect(
        RegExp(r"array\[[^\]]*'read_sensitive_note'[^\]]*\]")
            .hasMatch(allMigrationSql()),
        isFalse,
        reason: 'no seeded role should be handed this before a type needs it',
      );
    });
  });

  group('3. the type column is a real reference now', () {
    test('a typo cannot become a note type', () {
      expect(typesMigration(), contains('clinical_entries_type_fkey'));
      expect(typesMigration(),
          contains('references public.clinical_note_types (code)'));
    });

    test('the enum is gone, not merely unused', () {
      expect(typesMigration(), contains('drop type if exists public.clinical_entry_type'));
      expect(typesMigration(), contains('enum survived the migration'));
    });

    test('no existing note is left without a catalogue row', () {
      expect(typesMigration(), contains('hold a type with no catalogue row'));
    });
  });

  group('4. the timeline reads headers, not bodies', () {
    test('the view exists and omits the payload', () {
      final view = RegExp(
        r'create or replace view public\.clinical_note_headers\s*'
        r'(?:with \([^)]*\)\s*)?as(.*?);',
        dotAll: true,
      ).firstMatch(typesMigration());

      expect(view, isNotNull);
      expect(view!.group(1)!.contains('payload'), isFalse,
          reason: '§27: the timeline must not load a note body per row');
      expect(view.group(1), contains('status'));
      expect(view.group(1), contains('author_name'));
    });

    test('it reads as the caller, so the gate actually applies', () {
      // This assertion used to read the comment on the view, which claimed
      // the gate was inherited. It was not: a Postgres view runs as its owner
      // unless told otherwise, and in a scratch database a doctor without
      // read_sensitive_note saw one note through the table and two through
      // the view. Assert the mechanism, never the prose describing it.
      expect(typesMigration(), contains('security_invoker = true'),
          reason: 'without it the view returns the rows the select policy on '
              'clinical_entries withholds');
      expect(typesMigration(), contains('bypasses the'),
          reason: 'the migration should refuse to deploy an owner-rights view');
    });

    test('and needs no policy of its own', () {
      expect(
        RegExp(r'create policy\s+\w+\s+on\s+public\.clinical_note_headers')
            .hasMatch(allMigrationSql()),
        isFalse,
        reason: 'a policy here would be a second gate to keep in step with '
            'the first',
      );
    });
  });
}
