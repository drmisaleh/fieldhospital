import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';

// The client sends enum values by their Dart name -- rapidIntake posts
// `draft.triageLevel.name`, so a GREEN casualty goes over the wire as the
// literal 'nonUrgent'. The database has to accept that exact spelling.
//
// It did not. mci_rapid_intake resolved the level with
//     lower(trim(p_triage_level))::public.er_triage_level
// and the enum label is camelCase, so lower() produced 'nonurgent', the cast
// raised, an `exception when others` swallowed it, and the fallback wrote
// 'immediate'. Every GREEN casualty was filed as RED, silently, for every
// definition of the RPC from 20260919300000 to 20260920400000. The other four
// labels are lowercase already and round-tripped fine, which is exactly why
// nobody noticed: the bug only touched the minor casualties, and only ever
// moved them up.
//
// Nothing in the suite could catch it, because nothing in the suite runs SQL.
// These tests read the migrations as text instead -- the same approach
// sidebar_route_parity_test.dart takes to cross-file invariants.

final Directory migrations = Directory('supabase/migrations');

List<File> sqlFiles() {
  final files = migrations
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.sql'))
      .toList();
  // Migration order is filename order, so the last file defining a function
  // holds the definition actually in force.
  files.sort((a, b) => a.path.compareTo(b.path));
  return files;
}

/// The labels of a `create type ... as enum (...)` block, in declared order.
List<String> sqlEnumLabels(String typeName) {
  final block = RegExp(
    'create\\s+type\\s+public\\.$typeName\\s+as\\s+enum\\s*\\(([^)]*)\\)',
    caseSensitive: false,
  );
  for (final file in sqlFiles()) {
    final match = block.firstMatch(file.readAsStringSync());
    if (match == null) continue;
    return RegExp(r"'([^']+)'")
        .allMatches(match.group(1)!)
        .map((m) => m.group(1)!)
        .toList();
  }
  fail('No create type public.$typeName found in supabase/migrations');
}

/// The body of the last-applied definition of [functionName].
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

void main() {
  group('what the database will accept from the client', () {
    test('every triage level the app can send is a label the database has', () {
      final dartNames = ErTriageLevel.values.map((e) => e.name).toSet();
      final sqlLabels = sqlEnumLabels('er_triage_level').toSet();

      // Case-sensitive on purpose. 'nonUrgent' and 'nonurgent' are not the
      // same label to Postgres, and treating them as equal here is precisely
      // the assumption that filed every GREEN casualty as RED.
      expect(
        dartNames.difference(sqlLabels),
        isEmpty,
        reason: 'ErTriageLevel values the database cannot resolve',
      );
      expect(
        sqlLabels.difference(dartNames),
        isEmpty,
        reason: 'er_triage_level labels no ErTriageLevel value maps to',
      );
    });

    test('every gender the app can send is a label the database has', () {
      final dartNames = Gender.values.map((e) => e.name).toSet();
      final sqlLabels = sqlEnumLabels('gender').toSet();

      expect(dartNames.difference(sqlLabels), isEmpty);
      expect(sqlLabels.difference(dartNames), isEmpty);
    });

    test('rapid intake resolves a triage level without lowercasing it', () {
      final live = liveDefinitionOf('mci_rapid_intake');

      expect(
        RegExp(r'lower\s*\([^;]*\)\s*::\s*public\.er_triage_level')
            .hasMatch(live),
        isFalse,
        reason: 'lower() cannot resolve the camelCase label nonUrgent',
      );
      expect(
        live.contains('er_triage_level_from_text'),
        isTrue,
        reason: 'resolution must come from the enum itself, not a restatement',
      );
    });

    test('an unresolvable triage level is refused, not quietly made RED', () {
      final live = liveDefinitionOf('mci_rapid_intake');

      // The old code defaulted to 'immediate' inside `exception when others`,
      // which is what turned a parse failure into a clinical mis-filing.
      expect(
        RegExp(r'exception\s+when\s+others\s+then\s+v_triage\s*:=')
            .hasMatch(live.replaceAll(RegExp(r'\s+'), ' ')),
        isFalse,
        reason: 'a triage level that will not parse must raise, not default',
      );
    });
  });

  group('what happens when a casualty tag is already taken', () {
    // Auto-tagging bumped mci_incidents.casualty_seq and used the result with
    // no check that it was free. Colliding with a hand-typed paper tag raised
    // 23505, which rolled the increment back with it, so the next attempt
    // regenerated the identical colliding tag -- auto-tagging stayed dead for
    // the rest of the incident until somebody edited the counter by hand.
    for (final fn in ['mci_rapid_intake', 'enroll_encounter_in_mci']) {
      test('$fn searches past a tag that is already in use', () {
        final live = liveDefinitionOf(fn);

        expect(
          live.contains('casualty_seq = casualty_seq + 1'),
          isTrue,
          reason: 'allocation should still come from the locked counter',
        );
        expect(
          RegExp(r'exit\s+when\s+not\s+exists').hasMatch(live),
          isTrue,
          reason: 'the counter must be able to move past an occupied tag',
        );
        expect(
          live.contains('v_attempts'),
          isTrue,
          reason: 'the search must be bounded rather than spinning',
        );
      });
    }
  });
}
