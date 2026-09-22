import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';

// A permission the server enforces but the roles screen never lists is a
// permission nobody can grant. The server refuses, the administrator looks for
// the switch, and there is no switch. This walks every migration and asserts
// that anything has_permission() gates is something AppPermissions.all offers.
//
// It found issue_blood, which four blood bank functions had been enforcing
// since phase 3 while no role screen could hand it to anybody.

final Directory migrations = Directory('supabase/migrations');

/// Every permission the database gates on, and the files that gate on it.
///
/// Matches has_permission() and has_permission_strict() alike. The strict
/// variant exists because the ordinary one short-circuits role 'admin' to
/// true, which is wrong for a sealed MHPSS note — but a permission enforced
/// only by the strict function is just as ungrantable if the roles screen has
/// never heard of it, so both belong in this sweep.
Map<String, Set<String>> enforcedInSql() {
  final pattern = RegExp(r"has_permission(?:_strict)?\(\s*'([a-z_]+)'\s*\)");
  final found = <String, Set<String>>{};
  for (final file in migrations.listSync().whereType<File>()) {
    if (!file.path.endsWith('.sql')) continue;
    for (final m in pattern.allMatches(file.readAsStringSync())) {
      found
          .putIfAbsent(m.group(1)!, () => <String>{})
          .add(file.uri.pathSegments.last);
    }
  }
  return found;
}

void main() {
  test('the migrations are where this test thinks they are', () {
    expect(migrations.existsSync(), isTrue);
    expect(enforcedInSql(), isNotEmpty,
        reason: 'if this is empty the regex has stopped matching, not the '
            'database stopped checking');
  });

  test('every permission the server enforces can be granted from the roles '
      'screen', () {
    final catalogue = {for (final p in AppPermissions.all) p.code};
    final missing = <String, Set<String>>{};
    enforcedInSql().forEach((code, files) {
      if (!catalogue.contains(code)) missing[code] = files;
    });

    expect(
      missing,
      isEmpty,
      reason: missing.isEmpty
          ? ''
          : 'Enforced in SQL but absent from AppPermissions.all, so no '
              'administrator can grant it:\n${missing.entries.map((e) => '  ${e.key} — ${e.value.join(', ')}').join('\n')}',
    );
  });

  test('the blood bank permissions are all three, and all distinct', () {
    final codes = AppPermissions.all.map((p) => p.code).toList();
    for (final code in [
      AppPermissions.accessBloodBank,
      AppPermissions.manageBloodBank,
      AppPermissions.issueBlood,
    ]) {
      expect(codes, contains(code));
    }
    // Seeing the shelf, changing it, and putting blood in a patient are three
    // different powers on purpose.
    expect(
      {
        AppPermissions.accessBloodBank,
        AppPermissions.manageBloodBank,
        AppPermissions.issueBlood,
      },
      hasLength(3),
    );
  });

  test('no permission is listed twice', () {
    final codes = AppPermissions.all.map((p) => p.code).toList();
    expect(codes.toSet(), hasLength(codes.length));
  });
}
