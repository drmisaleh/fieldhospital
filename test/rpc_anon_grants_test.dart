import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Supabase grants EXECUTE on every new public function to anon by name, so
/// `revoke ... from public` alone leaves a function callable with nothing but
/// the anon key. A migration that revokes a function from public means it for
/// signed-in callers; this holds it to revoking anon as well, in the same
/// migration or a later one (20261002100000_signed_in_rpcs_refuse_anon.sql).
void main() {
  // Functions dropped since they were revoked: nothing left to grant.
  const retired = {
    'public.execute_disposition_order(uuid,public.encounter_disposition,timestamptz,jsonb)',
  };

  final revoke = RegExp(
    // Also inside `execute '...'`, where the statement ends at the quote.
    // The argument list is optional: a name alone is fine when unambiguous.
    r"revoke\s+(?:all|execute)\s+on\s+function\s+(public\.[a-z_0-9]+\s*(?:\([^)]*\))?)\s+from\s+([a-z_,\s]+?)'?;",
    caseSensitive: false,
  );

  String normalize(String signature) =>
      signature.toLowerCase().replaceAll(RegExp(r'\s+'), '');

  test('every function revoked from public is revoked from anon too', () {
    final fromPublic = <String, String>{};
    final fromAnon = <String>{};
    final files = Directory('supabase/migrations')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.sql'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      for (final m in revoke.allMatches(file.readAsStringSync())) {
        final signature = normalize(m.group(1)!);
        final roles = m.group(2)!.toLowerCase().split(',').map((r) => r.trim());
        if (roles.contains('public')) {
          fromPublic[signature] = file.uri.pathSegments.last;
        }
        if (roles.contains('anon')) fromAnon.add(signature);
      }
    }

    expect(fromPublic, isNotEmpty, reason: 'the pattern no longer matches');
    final open = {
      for (final e in fromPublic.entries)
        if (!fromAnon.contains(e.key) && !retired.contains(e.key))
          e.key: e.value,
    };
    expect(
      open,
      isEmpty,
      reason: 'Revoked from public but still executable by anon; add '
          '`revoke execute on function ... from anon`.',
    );
  });

  // A SECURITY DEFINER function runs past row-level security, so the anon
  // key reaches whatever it does unless it is revoked from anon
  // (20261002200000_definer_functions_refuse_anon.sql). These four answer
  // false for anon, and policies call them.
  const anonMayCall = {
    'has_permission',
    'has_permission_strict',
    'is_active_user',
    'is_admin',
  };

  test('every SECURITY DEFINER function is revoked from anon', () {
    final create = RegExp(
      r'create\s+(?:or\s+replace\s+)?function\s+public\.([a-z_0-9]+)\s*\((.*?)\bas\s+(\$[a-z_0-9]*\$)',
      caseSensitive: false,
      dotAll: true,
    );

    // Attributes may come before the body or after it:
    // `$$ language plpgsql security definer set search_path = public;`.
    String attributes(String sql, RegExpMatch m) {
      final tag = m.group(3)!;
      final close = sql.indexOf(tag, m.end);
      if (close < 0) return m.group(2)!;
      final from = close + tag.length;
      final end = sql.indexOf(';', from);
      return m.group(2)! + sql.substring(from, end < 0 ? sql.length : end);
    }
    final drop = RegExp(
      r'drop\s+function\s+(?:if\s+exists\s+)?public\.([a-z_0-9]+)',
      caseSensitive: false,
    );
    final revokedFromAnon = <String>{};
    // Name -> whether its latest definition is a definer, non-trigger one.
    final definer = <String, bool>{};
    final files = Directory('supabase/migrations')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.sql'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      final sql = file.readAsStringSync();
      // Statement order within a file matters: a drop then a create.
      final events = <(int, void Function())>[
        for (final m in create.allMatches(sql))
          (
            m.start,
            () {
              final header = attributes(sql, m).toLowerCase();
              definer[m.group(1)!.toLowerCase()] =
                  header.contains('security definer') &&
                  !RegExp(r'returns\s+trigger').hasMatch(header);
            },
          ),
        for (final m in drop.allMatches(sql))
          (m.start, () => definer.remove(m.group(1)!.toLowerCase())),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      for (final (_, apply) in events) {
        apply();
      }
      for (final m in revoke.allMatches(sql)) {
        final roles = m.group(2)!.toLowerCase().split(',').map((r) => r.trim());
        if (roles.contains('anon')) {
          revokedFromAnon.add(
            normalize(m.group(1)!).split('(').first.replaceFirst('public.', ''),
          );
        }
      }
    }

    expect(definer.values.where((d) => d), isNotEmpty,
        reason: 'the pattern no longer matches');
    final open = [
      for (final e in definer.entries)
        if (e.value &&
            !revokedFromAnon.contains(e.key) &&
            !anonMayCall.contains(e.key))
          e.key,
    ]..sort();
    expect(
      open,
      isEmpty,
      reason: 'SECURITY DEFINER and still executable by anon; add '
          '`revoke execute on function ... from public, anon` and grant it '
          'to authenticated, or list it in anonMayCall with the reason.',
    );
  });
}
