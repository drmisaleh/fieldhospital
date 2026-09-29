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
    r"revoke\s+(?:all|execute)\s+on\s+function\s+(public\.[a-z_0-9]+\s*\([^)]*\))\s+from\s+([a-z_,\s]+?)'?;",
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
}
