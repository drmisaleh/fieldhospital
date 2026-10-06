import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/role_definition.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';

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

  test('building checkpoint forms is its own permission', () {
    final codes = AppPermissions.all.map((p) => p.code).toSet();
    expect(codes, contains(AppPermissions.manageCheckpointForms));
    // A required form can stop a patient going home: not something that
    // comes with managing wards and beds.
    expect(
      AppPermissions.manageCheckpointForms,
      isNot(AppPermissions.configureFacility),
    );
  });

  test('consent has its own permissions, granted where operations are', () {
    final codes = AppPermissions.all.map((p) => p.code).toSet();
    expect(
      codes,
      containsAll([
        AppPermissions.recordConsent,
        AppPermissions.cosignEmergencyConsent,
        AppPermissions.manageConsentTemplates,
      ]),
    );
    // What a patient is told before an operation is clinical content, not
    // facility configuration.
    expect(
      AppPermissions.manageConsentTemplates,
      isNot(AppPermissions.configureFacility),
    );
    // The demo roles hold what 20261116100000 grants: whoever operates or
    // anaesthetises takes consent, and a nurse does not by default.
    final roles = {for (final r in MockAuthService.mockRoles) r.id: r};
    for (final id in ['doctor', 'surgeon', 'anesthetist']) {
      expect(
        roles[id]!.hasPermission(AppPermissions.recordConsent),
        isTrue,
        reason: id,
      );
    }
    expect(roles['nurse']!.hasPermission(AppPermissions.recordConsent), isFalse);
  });

  test('maintaining the test catalog is its own permission', () {
    final codes = AppPermissions.all.map((p) => p.code).toSet();
    expect(codes, contains(AppPermissions.manageLabCatalog));
    // Owning the building, running the bench, and deciding what "normal"
    // means are three different powers on purpose.
    expect(
      {
        AppPermissions.manageLabCatalog,
        AppPermissions.configureFacility,
        AppPermissions.enterLabResults,
      },
      hasLength(3),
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

  group('no role bypasses a permission check', () {
    /// Every migration, in the order Postgres applies them.
    ///
    /// Sorted, because these tests care which definition of a function is
    /// the last one — and Directory.listSync does not promise an order.
    String allSql() {
      final files = migrations
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.sql'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      return files.map((f) => f.readAsStringSync()).join('\n');
    }

    test('the live has_permission() does not name role admin', () {
      // It short-circuited admin to true from 20260904000000 until
      // 20260922900000. The last definition in migration order is the one
      // that runs, so this reads that one rather than the whole file set.
      final defs = RegExp(
        r'create or replace function public\.has_permission\(p_perm text\).*?\$\$;',
        dotAll: true,
      ).allMatches(allSql()).toList();
      expect(defs, isNotEmpty);
      expect(defs.last.group(0), isNot(contains("'admin'")),
          reason: 'the admin bypass is back in the current definition');
    });

    test('the strict variant keeps its own body rather than delegating', () {
      // If it became a wrapper, a convenience bypass re-added to
      // has_permission() would reach the MHPSS seal through it.
      final fn = RegExp(
        r'create or replace function public\.has_permission_strict.*?\$\$;',
        dotAll: true,
      ).firstMatch(allSql());
      expect(fn, isNotNull);
      expect(fn!.group(0), contains('r.permissions'));
      expect(fn.group(0), isNot(contains('public.has_permission(')));
    });

    test('the Dart side agrees: a role holds what its row says', () {
      // RoleDefinition.hasPermission carried the same short-circuit. A check
      // the client answers differently from the database is worse than no
      // check -- the screen offers a button the server then refuses.
      const admin = RoleDefinition(
        id: AppRoles.admin,
        name: 'Administrator',
        description: '',
        isSystem: true,
        permissions: ['manage_users'],
      );
      expect(admin.hasPermission('manage_users'), isTrue);
      expect(admin.hasPermission('read_mhpss_note'), isFalse);
      expect(admin.hasPermission('anything_at_all'), isFalse);
    });
  });

  test('entering verbal orders is its own permission, apart from care plans', () {
    final codes = AppPermissions.all.map((p) => p.code).toSet();
    expect(codes, contains(AppPermissions.enterVerbalOrder));
    expect(AppPermissions.enterVerbalOrder, isNot(AppPermissions.nursingCarePlans));
    // The ward keeps what it could do: the nurse holds both.
    final nurse = MockAuthService.mockRoles.firstWhere((r) => r.id == 'nurse');
    expect(nurse.hasPermission(AppPermissions.enterVerbalOrder), isTrue);
    expect(nurse.hasPermission(AppPermissions.nursingCarePlans), isTrue);
  });

  test('the specialists give and cosign verbal orders, as the other doctors do', () {
    expect(AppPermissions.all.map((p) => p.code), contains(AppPermissions.cosignVerbalOrder));
    for (final id in ['doctor', 'surgeon', 'anesthetist']) {
      final role = MockAuthService.mockRoles.firstWhere((r) => r.id == id);
      expect(role.hasPermission(AppPermissions.cosignVerbalOrder), isTrue, reason: id);
    }
    // The ward enters them; it does not give them.
    final nurse = MockAuthService.mockRoles.firstWhere((r) => r.id == 'nurse');
    expect(nurse.hasPermission(AppPermissions.cosignVerbalOrder), isFalse);
  });

  test('no permission is listed twice', () {
    final codes = AppPermissions.all.map((p) => p.code).toList();
    expect(codes.toSet(), hasLength(codes.length));
  });
}
