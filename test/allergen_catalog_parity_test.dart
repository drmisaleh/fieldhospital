// The allergen catalog is seeded twice: by the migration, for the database,
// and by lib/data/models/allergen_catalog.dart, for the mock, the tests and
// the moment before the database answers. A code in one and not the other
// is an allergy the app can record and the server cannot match, or the
// other way round.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/allergen_catalog.dart';

void main() {
  final sql = File(
    'supabase/migrations/20260927200000_allergen_catalog_and_formulary_allergens.sql',
  ).readAsStringSync();

  List<String> quoted(String? list) =>
      RegExp(r"'([^']*)'").allMatches(list ?? '').map((m) => m.group(1)!).toList();

  final allergenRows = RegExp(
    r"^\s*\('([a-z0-9_]+)', '([^']*)', '(\w+)', (null|'[a-z0-9_]+'), (true|false), "
    r"(array\[[^\]]*\]|'\{\}'::text\[\]), (\d+)\)",
    multiLine: true,
  ).allMatches(sql).toList();

  test('the migration seeds exactly the Dart allergens', () {
    expect(allergenRows, hasLength(kAllergenSeed.length));
    final byCode = {for (final a in kAllergenSeed) a.code: a};
    for (final m in allergenRows) {
      final a = byCode[m.group(1)];
      expect(a, isNotNull, reason: '${m.group(1)} is in SQL only');
      expect(m.group(2), a!.name, reason: a.code);
      expect(m.group(3), a.kind.name, reason: a.code);
      expect(m.group(4) == 'null' ? null : quoted(m.group(4)).single, a.parentCode, reason: a.code);
      expect(m.group(5) == 'true', a.classEffect, reason: a.code);
      expect(m.group(6)!.startsWith("'{}'") ? <String>[] : quoted(m.group(6)), a.synonyms, reason: a.code);
      expect(int.parse(m.group(7)!), a.sortOrder, reason: a.code);
    }
  });

  test('the migration seeds exactly the Dart cross-reactions', () {
    final rows = RegExp(
      r"^\s*\('([a-z0-9_]+)', '([a-z0-9_]+)', '(low|moderate|high)', '([^']*)'\)",
      multiLine: true,
    ).allMatches(sql).map((m) => '${m.group(1)}>${m.group(2)}:${m.group(3)}:${m.group(4)}').toSet();
    final dart = {
      for (final c in kCrossReactivitySeed) '${c.fromCode}>${c.toCode}:${c.risk.name}:${c.note}',
    };
    expect(rows, dart);
  });

  test('the migration tags the formulary exactly as the Dart seed does', () {
    final rows = RegExp(r"^\s*\('([^']+)', '([a-z0-9_]+)'\)", multiLine: true)
        .allMatches(sql.substring(sql.indexOf('insert into public.drug_product_allergens')))
        .map((m) => '${m.group(1)}>${m.group(2)}')
        .toSet();
    final dart = {
      for (final e in kFormularyAllergenSeed.entries)
        for (final c in e.value) '${e.key}>$c',
    };
    expect(rows, dart);
  });

  test('every generic in the formulary seed is tagged', () {
    final formulary = File('supabase/migrations/20260911234000_drug_products.sql').readAsStringSync();
    final generics = RegExp(r"^\s*\('([^']+)', '(?:injection|tablet|capsule|infusion|inhaler)'", multiLine: true)
        .allMatches(formulary)
        .map((m) => m.group(1)!.trim().toLowerCase())
        .toSet();
    expect(generics, isNotEmpty);
    expect(kFormularyAllergenSeed.keys.toSet(), containsAll(generics));
  });

  test('the kind check allows exactly AllergenKind', () {
    final check = RegExp(r'kind\s+text not null check \(kind in \((.*?)\)\)', dotAll: true).firstMatch(sql);
    expect(quoted(check!.group(1)).toSet(), AllergenKind.values.map((k) => k.name).toSet());
  });

  test('the risk check allows exactly CrossReactivityRisk', () {
    final check = RegExp(r"risk\s+text not null check \(risk in \((.*?)\)\)").firstMatch(sql);
    expect(quoted(check!.group(1)).toSet(), CrossReactivityRisk.values.map((r) => r.name).toSet());
  });

  group('the seed is well formed', () {
    final codes = {for (final a in kAllergenSeed) a.code};

    test('codes are unique and snake_case', () {
      expect(codes, hasLength(kAllergenSeed.length));
      for (final c in codes) {
        expect(RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(c), isTrue, reason: c);
      }
    });

    test('every parent exists and comes first', () {
      final seen = <String>{};
      for (final a in kAllergenSeed) {
        if (a.parentCode != null) {
          expect(seen, contains(a.parentCode), reason: '${a.code} before ${a.parentCode}');
        }
        seen.add(a.code);
      }
    });

    test('no loops', () {
      final catalog = AllergyCatalog.seeded;
      for (final a in kAllergenSeed) {
        final line = catalog.lineage(a.code);
        expect(line.toSet(), hasLength(line.length), reason: a.code);
        expect(catalog.byCode(line.last)?.parentCode, isNull, reason: a.code);
      }
    });

    test('cross-reactions and formulary tags name real codes', () {
      for (final c in kCrossReactivitySeed) {
        expect(codes, containsAll({c.fromCode, c.toCode}));
      }
      for (final tags in kFormularyAllergenSeed.values) {
        expect(codes, containsAll(tags));
      }
    });

    test('synonyms are lower case', () {
      for (final a in kAllergenSeed) {
        for (final s in a.synonyms) {
          expect(s, s.toLowerCase(), reason: a.code);
        }
      }
    });
  });
}
